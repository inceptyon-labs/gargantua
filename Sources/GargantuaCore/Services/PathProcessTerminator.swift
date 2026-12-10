import Foundation

#if canImport(Darwin)
    import Darwin
#endif

public protocol PathProcessTerminating: Sendable {
    /// Terminates this user's processes whose executable lives under any of `paths`
    /// (SIGTERM, then SIGKILL after `timeout`). Returns pids still alive.
    func terminateProcesses(under paths: [String], timeout: TimeInterval) async -> [Int32]
    /// Processes that would be terminated (for plan review / dry run).
    func processes(under paths: [String]) -> [RawProcessSample]
}

public struct DefaultPathProcessTerminator: PathProcessTerminating {
    private let snapshots: any ProcessSnapshotProviding
    private let currentUID: uid_t
    private let signal: @Sendable (Int32, Int32) -> Int32
    private let isAlive: @Sendable (Int32) -> Bool

    public init(
        snapshots: any ProcessSnapshotProviding = DefaultProcessSnapshotProvider(),
        currentUID: uid_t = getuid(),
        signal: @escaping @Sendable (Int32, Int32) -> Int32 = { kill($0, $1) },
        isAlive: @escaping @Sendable (Int32) -> Bool = { kill($0, 0) == 0 }
    ) {
        self.snapshots = snapshots
        self.currentUID = currentUID
        self.signal = signal
        self.isAlive = isAlive
    }

    public func processes(under paths: [String]) -> [RawProcessSample] {
        let roots = Self.normalizedRoots(paths)
        guard !roots.isEmpty else { return [] }
        let ownPID = getpid()
        return snapshots.snapshot().filter { sample in
            guard sample.uid == currentUID, sample.pid != ownPID, sample.pid > 0,
                  let executable = sample.executablePath, !executable.isEmpty
            else { return false }
            let candidates = [
                executable,
                URL(fileURLWithPath: executable).resolvingSymlinksInPath().path,
            ]
            return candidates.contains { candidate in
                roots.contains { candidate == $0 || candidate.hasPrefix($0 + "/") }
            }
        }
    }

    public func terminateProcesses(under paths: [String], timeout: TimeInterval) async -> [Int32] {
        var pending = processes(under: paths).map(\.pid)
        guard !pending.isEmpty else { return [] }
        for pid in pending {
            _ = signal(pid, SIGTERM)
        }

        let deadline = Date().addingTimeInterval(max(0, timeout))
        pending = pending.filter(isAlive)
        while !pending.isEmpty, Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
            pending = pending.filter(isAlive)
        }

        for pid in pending {
            _ = signal(pid, SIGKILL)
        }
        if !pending.isEmpty {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return pending.filter(isAlive)
    }

    private static func normalizedRoots(_ paths: [String]) -> Set<String> {
        var roots = Set<String>()
        for path in paths where !path.isEmpty {
            let url = URL(fileURLWithPath: path)
            for candidate in [url.standardizedFileURL.path, url.resolvingSymlinksInPath().path] {
                if candidate.isEmpty || candidate == "/" { continue }
                roots.insert(candidate)
            }
        }
        return roots
    }
}
