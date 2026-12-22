import Foundation
import Testing

/// Every suite that runs the real `hdiutil` is nested here so they run one at
/// a time. Run in parallel, several creates and attaches at once make the
/// disk-image helper refuse with "Resource temporarily unavailable" for longer
/// than the verifier's attach retries wait: CI hit it with five suites
/// attaching in the same second. CI also runs them in a step of their own,
/// selected by this type's name, away from the rest of the parallel suite.
@Suite(.serialized)
enum RealDiskImageTests {
    /// Runs `hdiutil` and returns nil on success, or its exit status and error
    /// output. Don't pass `-quiet`: it closes stderr, which loses the reason.
    static func hdiutilFailure(_ arguments: [String], input: String = "") throws -> String? {
        // Files rather than pipes: a child spawned by another test can inherit
        // a pipe's write end and hold off its end-of-file.
        let directory = try AppReleaseInstallFixtures.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdin = directory.appendingPathComponent("stdin")
        let stderr = directory.appendingPathComponent("stderr")
        try Data(input.utf8).write(to: stdin)
        try Data().write(to: stderr)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardInput = try FileHandle(forReadingFrom: stdin)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = try FileHandle(forWritingTo: stderr)
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus != 0 else { return nil }
        let message = try String(contentsOf: stderr, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        return "hdiutil \(arguments.first ?? "") exited with status \(process.terminationStatus): \(message)"
    }
}
