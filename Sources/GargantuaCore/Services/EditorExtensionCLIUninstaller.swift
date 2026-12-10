import Foundation

public struct EditorCLIInvocation: Sendable, Equatable {
    public let executable: URL
    public let arguments: [String]

    public init(executable: URL, arguments: [String]) {
        self.executable = executable
        self.arguments = arguments
    }

    public var displayCommand: String {
        ([executable.path] + arguments).joined(separator: " ")
    }
}

public protocol EditorExtensionUninstalling: Sendable {
    /// Empty when the editor app or its CLI is missing.
    func invocations(for reference: EditorExtensionReference) -> [EditorCLIInvocation]
    /// True if at least one invocation ran and every one exited 0.
    func uninstall(_ reference: EditorExtensionReference) -> Bool
}

public struct EditorExtensionCLIUninstaller: EditorExtensionUninstalling {
    private let runner: any ProcessRunner
    private let timeout: TimeInterval
    private let fileExists: @Sendable (String) -> Bool

    public init(
        runner: any ProcessRunner = DefaultProcessRunner(),
        timeout: TimeInterval = 60,
        fileExists: @escaping @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) {
        self.runner = runner
        self.timeout = timeout
        self.fileExists = fileExists
    }

    public func invocations(for reference: EditorExtensionReference) -> [EditorCLIInvocation] {
        guard EditorExtensionReference.isValidExtensionID(reference.extensionID),
              let appPath = reference.editorAppPath, let cliName = reference.cliName,
              !appPath.isEmpty, !cliName.isEmpty
        else { return [] }
        let executable = URL(fileURLWithPath: appPath)
            .appendingPathComponent("Contents/Resources/app/bin/\(cliName)")
        guard fileExists(executable.path) else { return [] }

        let base = ["--uninstall-extension", reference.extensionID]
        var result: [EditorCLIInvocation] = []
        if reference.inDefaultProfile {
            result.append(EditorCLIInvocation(executable: executable, arguments: base))
        }
        for profile in reference.profileNames where !profile.hasPrefix("-") && !profile.isEmpty {
            result.append(EditorCLIInvocation(executable: executable, arguments: base + ["--profile", profile]))
        }
        return result
    }

    public func uninstall(_ reference: EditorExtensionReference) -> Bool {
        let all = invocations(for: reference)
        guard !all.isEmpty else { return false }
        var allSucceeded = true
        for invocation in all {
            do {
                let output = try runner.run(
                    executable: invocation.executable,
                    arguments: invocation.arguments,
                    timeout: timeout
                )
                if output.exitCode != 0 { allSucceeded = false }
            } catch {
                allSucceeded = false
            }
        }
        return allSucceeded
    }
}
