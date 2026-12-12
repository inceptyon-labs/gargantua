import Foundation

/// Shared lookup rules for the `claude` and `codex` CLIs.
enum CLIExecutableLookup {
    /// Install locations searched after `PATH`. An app opened from Finder or the Dock gets
    /// launchd's `PATH` (`/usr/bin:/bin:/usr/sbin:/sbin`), which holds none of them.
    static func standardLocations(for name: String, environment: [String: String]) -> [String] {
        let home = environment["HOME"] ?? NSHomeDirectory()
        var locations = ["\(home)/.local/bin/\(name)"]
        if name == "claude" {
            locations.append("\(home)/.claude/local/claude")
        }
        locations += ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)"]
        return locations
    }

    /// True for a path that exists and is a folder, after following symlinks.
    static func isFolder(_ path: String, fileManager: FileManager) -> Bool {
        var isDirectory: ObjCBool = false
        return fileManager.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// True for an executable file. A folder passes `isExecutableFile` (you can open it), so it's
    /// ruled out here; running it would fail `ExecutableTrustPolicy` with "not a regular file".
    static func isRunnableFile(_ path: String, fileManager: FileManager) -> Bool {
        !isFolder(path, fileManager: fileManager) && fileManager.isExecutableFile(atPath: path)
    }

    /// The first runnable `name` on `PATH`, then in the standard locations.
    static func find(
        _ name: String,
        environment: [String: String],
        standardLocations: [String]?,
        fileManager: FileManager
    ) -> URL? {
        let pathCandidates = (environment["PATH"] ?? "")
            .split(separator: ":", omittingEmptySubsequences: true)
            .map { URL(fileURLWithPath: String($0)).appendingPathComponent(name).path }
        let candidates = pathCandidates
            + (standardLocations ?? Self.standardLocations(for: name, environment: environment))
        return candidates.first { isRunnableFile($0, fileManager: fileManager) }.map { URL(fileURLWithPath: $0) }
    }
}
