import Foundation

/// Which paths running processes and background jobs are using.
///
/// A folder's timestamps don't show this: a service can run from a `.venv` for
/// weeks without changing anything in it.
struct PathUseIndex: Sendable {
    struct Use: Sendable {
        let path: String
        /// A sentence for the item's explanation.
        let note: String
    }

    /// Every used path and each folder above it.
    private var notes: [String: String] = [:]

    init(uses: [Use]) {
        for use in uses {
            var path = Self.normalized(use.path)
            while path.count > 1, notes[path] == nil {
                notes[path] = use.note
                path = (path as NSString).deletingLastPathComponent
            }
        }
    }

    /// Why `folder` is in use, or nil when nothing uses it or anything inside it.
    /// Also looked up with symlinks resolved, as working folders are reported that way.
    func note(forFolder folder: String) -> String? {
        notes[Self.normalized(folder)]
            ?? notes[Self.normalized(URL(fileURLWithPath: folder).resolvingSymlinksInPath().path)]
    }

    static func current() -> PathUseIndex {
        PathUseIndex(uses: runningProcesses() + backgroundJobs(DefaultLaunchdItemIndex().enumerate()))
    }

    // MARK: - Sources

    /// Other users' processes only report their executable.
    static func runningProcesses() -> [Use] {
        let own = ProcessInfo.processInfo.processIdentifier
        return ProcessTable.pids().filter { $0 > 0 && $0 != own }.flatMap { pid -> [Use] in
            let command = ProcessTable.command(for: pid)
            guard let executable = ProcessTable.executablePath(for: pid) ?? command?.executable else { return [] }
            // The working folder matters: a Homebrew Python started from a venv
            // reports only the Homebrew path.
            let folder = ProcessTable.workingDirectory(for: pid)
            let named = [command?.executable].compactMap { $0 } + (command?.arguments ?? [])
            let used = [executable, folder].compactMap { $0 } + named.flatMap { paths(in: $0, relativeTo: folder) }
            let name = (executable as NSString).lastPathComponent
            return Set(used).map { Use(path: $0, note: "In use by “\(name)” (process \(pid)).") }
        }
    }

    /// Jobs count even when they aren't running, since a scheduled one needs its files later.
    static func backgroundJobs(_ items: [LaunchdItem]) -> [Use] {
        items.compactMap(\.plist).flatMap { plist in
            let named = [plist.program].compactMap { $0 } + plist.programArguments
            let used = named.flatMap { paths(in: $0, relativeTo: plist.workingDirectory) }
            return (used + [plist.workingDirectory].compactMap { $0 })
                .map { Use(path: $0, note: "Used by the background job \(plist.label).") }
        }
    }

    /// The paths an argument names: the whole argument, the value of `--flag=/path`,
    /// or any word of a command line such as `sh -c "cd /path && ./run"`.
    static func paths(in argument: String, relativeTo folder: String?) -> [String] {
        let value = argument.split(separator: "=", maxSplits: 1).last.map(String.init)
        let words = argument.split { " \t\n'\"=:;&|()<>".contains($0) }.map(String.init)
        return ([argument, value].compactMap { $0 } + words).compactMap { word in
            for home in ["~/", "$HOME/"] where word.hasPrefix(home) {
                return NSHomeDirectory() + "/" + word.dropFirst(home.count)
            }
            if word.hasPrefix("/") { return word }
            guard word.contains("/"), let folder else { return nil }
            return "\(folder)/\(word)"
        }
    }

    /// Case is ignored because the default macOS volume ignores it.
    private static func normalized(_ path: String) -> String {
        PrivilegedRemovabilityPolicy.canonical((path as NSString).standardizingPath).lowercased()
    }
}
