import Foundation
import Testing
@testable import GargantuaCore

extension ClaudeCodeAgentTests {
    @Test("CLI resolver uses configured executable path")
    func cliResolverUsesConfiguredPath() throws {
        let executable = try makeExecutable(named: "claude")
        let configuration = ClaudeCodeAgentConfiguration(isEnabled: true, cliPath: executable.path)
        let resolved = try ClaudeCodeCLIResolver(environment: [:]).resolve(configuration: configuration)

        #expect(resolved == executable)
    }

    @Test("CLI resolver falls back to PATH")
    func cliResolverFallsBackToPath() throws {
        let executable = try makeExecutable(named: "claude")
        let resolver = ClaudeCodeCLIResolver(environment: [
            "PATH": executable.deletingLastPathComponent().path,
        ])

        let resolved = try resolver.resolve(configuration: ClaudeCodeAgentConfiguration(isEnabled: true))

        #expect(resolved == executable)
    }

    @Test("CLI resolver refuses a folder as the configured path")
    func cliResolverRefusesFolder() throws {
        let folder = try makeTemporaryDirectory()
        let configuration = ClaudeCodeAgentConfiguration(isEnabled: true, cliPath: folder.path)

        #expect(throws: ClaudeCodeAgentError.cliIsFolder(folder.path)) {
            try ClaudeCodeCLIResolver(environment: [:]).resolve(configuration: configuration)
        }
    }

    @Test("CLI resolver skips a folder named claude and finds it in a standard location")
    func cliResolverSearchesStandardLocations() throws {
        let folderOnPath = try makeTemporaryDirectory()
        try FileManager.default.createDirectory(
            at: folderOnPath.appendingPathComponent("claude"),
            withIntermediateDirectories: false
        )
        let executable = try makeExecutable(named: "claude")
        let resolver = ClaudeCodeCLIResolver(
            environment: ["PATH": folderOnPath.path],
            standardLocations: [executable.path]
        )

        let resolved = try resolver.resolve(configuration: ClaudeCodeAgentConfiguration(isEnabled: true))

        #expect(resolved == executable)
    }

    @Test("Failure detail prefers the result error and flags sign-in problems")
    func failureDetailUsesClaudeCodesError() {
        let result = ClaudeCodeStreamTerminalResult(
            subtype: "error_during_execution", isError: true, durationMs: nil, numTurns: nil,
            totalCostUsd: nil, resultText: nil, errors: ["OAuth token has expired"], model: nil
        )
        let events = [ClaudeCodeAgentTranscriptEvent(stream: .stderr, message: "something else\n")]

        let detail = ClaudeCodeAgentSessionController.failureDetail(terminalResult: result, events: events)
        #expect(detail == "OAuth token has expired")
        #expect(ClaudeCodeAgentSessionController.isSignInProblem(detail ?? ""))
        #expect(ClaudeCodeAgentSessionController.failureDetail(terminalResult: nil, events: events) == "something else")
    }

    @Test("Configuration decodes older stored payloads with scheduled audits off")
    func configurationDecodesOlderPayloads() throws {
        let data = Data(#"{"isEnabled":true,"cliPath":"/bin/claude","maxTurns":3,"allowDestructiveMCPTools":true}"#.utf8)
        let configuration = try JSONDecoder().decode(ClaudeCodeAgentConfiguration.self, from: data)

        #expect(configuration.isEnabled)
        #expect(configuration.runAfterScheduledScans == false)
    }
}
