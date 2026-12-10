import Foundation
import Testing
@testable import GargantuaCore

@Suite("EditorExtensionCLIUninstaller")
struct EditorExtensionCLIUninstallerTests {
    private struct StubRunner: ProcessRunner {
        var exitCode: Int32 = 0
        var shouldThrow = false
        func run(executable _: URL, arguments _: [String]) throws -> ProcessOutput {
            if shouldThrow { throw ProcessRunnerStubError.boom }
            return ProcessOutput(stdout: "", stderr: "", exitCode: exitCode)
        }
    }

    private enum ProcessRunnerStubError: Error { case boom }

    static func reference(
        appPath: String? = "/Applications/Visual Studio Code.app",
        cli: String? = "code",
        profiles: [String] = [],
        id: String = "amazonwebservices.amazon-q-vscode",
        inDefaultProfile: Bool = true
    ) -> EditorExtensionReference {
        EditorExtensionReference(
            editorID: "vscode", editorName: "VS Code", extensionID: id,
            publisher: "amazonwebservices", version: "1.0.0", userDataDirectory: "/u", extensionsDirectory: "/e",
            editorAppPath: appPath, cliName: cli, profileNames: profiles,
            sharedWithOtherInstalls: false, otherRegisteredExtensionIDs: [],
            inDefaultProfile: inDefaultProfile
        )
    }

    private func uninstaller(runner: StubRunner = StubRunner(), exists: Bool = true) -> EditorExtensionCLIUninstaller {
        EditorExtensionCLIUninstaller(runner: runner, fileExists: { _ in exists })
    }

    @Test("builds a default-profile invocation plus one per named profile")
    func invocations() {
        let list = uninstaller().invocations(for: Self.reference(profiles: ["Work", "Play"]))
        let exe = "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"
        #expect(list.map(\.executable.path) == [exe, exe, exe])
        #expect(list.map(\.arguments) == [
            ["--uninstall-extension", "amazonwebservices.amazon-q-vscode"],
            ["--uninstall-extension", "amazonwebservices.amazon-q-vscode", "--profile", "Work"],
            ["--uninstall-extension", "amazonwebservices.amazon-q-vscode", "--profile", "Play"],
        ])
        #expect(list[0].displayCommand == "\(exe) --uninstall-extension amazonwebservices.amazon-q-vscode")
    }

    @Test("no invocations when the app, cli or executable is missing")
    func missingEditor() {
        #expect(uninstaller().invocations(for: Self.reference(appPath: nil)).isEmpty)
        #expect(uninstaller().invocations(for: Self.reference(cli: nil)).isEmpty)
        #expect(uninstaller(exists: false).invocations(for: Self.reference()).isEmpty)
        #expect(!uninstaller(exists: false).uninstall(Self.reference()))
    }

    @Test("uninstall succeeds only when every invocation exits 0")
    func exitCodes() {
        #expect(uninstaller().uninstall(Self.reference(profiles: ["Work"])))
        #expect(!uninstaller(runner: StubRunner(exitCode: 1)).uninstall(Self.reference()))
    }

    @Test("a runner error fails the uninstall")
    func runnerThrows() {
        #expect(!uninstaller(runner: StubRunner(shouldThrow: true)).uninstall(Self.reference()))
    }

    @Test("invalid ids and dash-prefixed profiles produce no invocations")
    func invalidInput() {
        for id in ["*.*", "-x.y", "a..b", "pub/x.y"] {
            #expect(!EditorExtensionReference.isValidExtensionID(id))
            #expect(uninstaller().invocations(for: Self.reference(id: id)).isEmpty)
        }
        #expect(EditorExtensionReference.isValidExtensionID("ms-vscode.cpptools"))
        let list = uninstaller().invocations(for: Self.reference(profiles: ["-evil", "Work"]))
        #expect(list.count == 2)
        #expect(list.last?.arguments.suffix(2) == ["--profile", "Work"])
    }

    @Test("default-profile command runs only when the default registry lists the id")
    func defaultProfileOnly() {
        let list = uninstaller().invocations(for: Self.reference(profiles: ["Work"], inDefaultProfile: false))
        #expect(list.map(\.arguments.count) == [4])
        #expect(!uninstaller().uninstall(Self.reference(inDefaultProfile: false)))
    }
}
