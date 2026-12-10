import Foundation
import Testing
@testable import GargantuaCore

@Suite("PathProcessTerminator")
struct PathProcessTerminatorTests {
    private struct StubSnapshots: ProcessSnapshotProviding {
        let samples: [RawProcessSample]
        func snapshot() -> [RawProcessSample] { samples }
    }

    private final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var _signals: [(Int32, Int32)] = []
        private var _alive: Set<Int32>
        private let diesOnTerm: Set<Int32>

        init(alive: Set<Int32>, diesOnTerm: Set<Int32>) {
            _alive = alive
            self.diesOnTerm = diesOnTerm
        }

        var signals: [(pid: Int32, sig: Int32)] { lock.withLock { _signals.map { (pid: $0.0, sig: $0.1) } } }

        func send(_ pid: Int32, _ sig: Int32) -> Int32 {
            lock.withLock {
                _signals.append((pid, sig))
                if sig == SIGKILL || (sig == SIGTERM && diesOnTerm.contains(pid)) { _alive.remove(pid) }
            }
            return 0
        }

        func isAlive(_ pid: Int32) -> Bool { lock.withLock { _alive.contains(pid) } }
    }

    private static func sample(_ pid: Int32, uid: UInt32 = 501, path: String?) -> RawProcessSample {
        RawProcessSample(
            pid: pid, parentPID: 1, uid: uid, command: "x", executablePath: path,
            startTimeUnixSeconds: 0, cpuTimeNanoseconds: 0, residentBytes: 0, sampledAt: Date()
        )
    }

    private static func terminator(
        _ samples: [RawProcessSample],
        recorder: Recorder = Recorder(alive: [], diesOnTerm: [])
    ) -> DefaultPathProcessTerminator {
        DefaultPathProcessTerminator(
            snapshots: StubSnapshots(samples: samples),
            currentUID: 501,
            signal: { recorder.send($0, $1) },
            isAlive: { recorder.isAlive($0) }
        )
    }

    @Test("matches executables under a path, skips other uids, siblings and pid of self")
    func matching() {
        let t = Self.terminator([
            Self.sample(10, path: "/cache/aws/node"),
            Self.sample(11, path: "/cache/aws"),
            Self.sample(12, path: "/cache/aws2/node"),
            Self.sample(13, uid: 0, path: "/cache/aws/node"),
            Self.sample(14, path: nil),
            Self.sample(getpid(), path: "/cache/aws/self"),
        ])
        #expect(t.processes(under: ["/cache/aws"]).map(\.pid) == [10, 11])
    }

    @Test("matches a running symlinked executable but doesn't follow planned symlinks")
    func symlinkResolved() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ppt-\(UUID().uuidString)")
        let real = root.appendingPathComponent("real")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        FileManager.default.createFile(atPath: real.appendingPathComponent("bin").path, contents: Data())
        defer { try? FileManager.default.removeItem(at: root) }
        let resolved = real.resolvingSymlinksInPath().path

        let viaLinkPlanned = Self.terminator([Self.sample(20, path: resolved + "/bin")])
        #expect(viaLinkPlanned.processes(under: [link.path]).isEmpty)

        let viaLinkRunning = Self.terminator([Self.sample(21, path: link.path + "/bin")])
        #expect(viaLinkRunning.processes(under: [resolved]).map(\.pid) == [21])
    }

    @Test("empty and root paths never match everything")
    func guardsAgainstBroadPaths() {
        let t = Self.terminator([Self.sample(30, path: "/usr/bin/thing")])
        #expect(t.processes(under: ["", "/"]).isEmpty)
    }

    @Test("sends SIGTERM and returns nothing when the process exits")
    func sigtermOnly() async {
        let rec = Recorder(alive: [40], diesOnTerm: [40])
        let t = Self.terminator([Self.sample(40, path: "/p/bin")], recorder: rec)
        let left = await t.terminateProcesses(under: ["/p"], timeout: 1)
        #expect(left.isEmpty)
        #expect(rec.signals.map(\.sig) == [SIGTERM])
    }

    @Test("SIGKILLs a survivor after the timeout")
    func sigkillSurvivor() async {
        let rec = Recorder(alive: [50, 51], diesOnTerm: [51])
        let t = Self.terminator(
            [Self.sample(50, path: "/p/a"), Self.sample(51, path: "/p/b")],
            recorder: rec
        )
        let left = await t.terminateProcesses(under: ["/p"], timeout: 0.2)
        #expect(left.isEmpty)
        let sigs = rec.signals
        #expect(sigs.filter { $0.sig == SIGTERM }.map(\.pid).sorted() == [50, 51])
        #expect(sigs.filter { $0.sig == SIGKILL }.map(\.pid) == [50])
    }

    @Test("does not SIGKILL a pid that no longer matches")
    func skipsReusedPID() async {
        let rec = Recorder(alive: [60], diesOnTerm: [])
        let snapshots = FlippingSnapshots(first: [Self.sample(60, path: "/p/a")], later: [Self.sample(60, path: "/usr/bin/other")])
        let t = DefaultPathProcessTerminator(
            snapshots: snapshots, currentUID: 501, signal: rec.send, isAlive: rec.isAlive
        )
        _ = await t.terminateProcesses(under: ["/p"], timeout: 0.1)
        #expect(rec.signals.filter { $0.sig == SIGKILL }.isEmpty)
    }

    private final class FlippingSnapshots: ProcessSnapshotProviding, @unchecked Sendable {
        private let lock = NSLock()
        private var calls = 0
        let first: [RawProcessSample]
        let later: [RawProcessSample]
        init(first: [RawProcessSample], later: [RawProcessSample]) { self.first = first; self.later = later }
        func snapshot() -> [RawProcessSample] {
            lock.withLock { calls += 1; return calls == 1 ? first : later }
        }
    }
}
