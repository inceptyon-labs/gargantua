import Foundation
import Testing
@testable import GargantuaCore

@Suite("PathUseIndex")
struct PathUseIndexTests {
    @Test("A folder is in use when a used path is it or inside it, ignoring case")
    func containment() {
        let index = PathUseIndex(uses: [.init(path: "/Users/me/App/.venv/bin/python", note: "used")])
        #expect(index.note(forFolder: "/Users/me/app/.venv") == "used")
        #expect(index.note(forFolder: "/Users/me/App/.venv/bin/python") == "used")
        #expect(index.note(forFolder: "/Users/me/App/.venv/lib") == nil)
        #expect(index.note(forFolder: "/Users/me/App/.ven") == nil)
    }

    @Test("A path used through a symlink counts for the real folder, but a venv's link to Python still counts for the venv")
    func symlinkedPaths() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("path-use-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func path(_ name: String) -> String { root.appendingPathComponent(name).path }
        try FileManager.default.createDirectory(atPath: path("real/.venv/bin"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: root.appendingPathComponent("python3"))
        try FileManager.default.createSymbolicLink(atPath: path("real/.venv/bin/python"), withDestinationPath: path("python3"))
        try FileManager.default.createSymbolicLink(atPath: path("link"), withDestinationPath: path("real"))

        let command = PathUseIndex(uses: [.init(path: path("link/.venv/bin/python"), note: "used")])
        #expect(command.note(forFolder: path("real/.venv")) == "used")
        let workingFolder = PathUseIndex(uses: [.init(path: path("link"), note: "used")])
        #expect(workingFolder.note(forFolder: path("real")) == "used")
    }

    @Test("Finds paths with spaces, and paths inside a nested command", arguments: [
        ("cd '/work/my app' && ./run", "/work/my app"),
        ("cd \"/work/my app\"; ./run", "/work/my app"),
        ("cd /work/my\\ app && ./run", "/work/my app"),
        ("sh -c 'cd /work/app && ./run'", "/work/app"),
    ])
    func shellCommands(command: String, path: String) {
        #expect(PathUseIndex.paths(in: command, relativeTo: nil).contains(path))
    }

    @Test("Finds the paths a background job names", arguments: [
        LaunchdPlist(label: "job", program: "/work/app/.venv/bin/run"),
        LaunchdPlist(label: "job", programArguments: ["/usr/bin/op", "run", "--", "/work/app/.venv/bin/run", "gate"]),
        LaunchdPlist(label: "job", programArguments: ["/usr/bin/tool", "--python=/work/app/.venv/bin/python"]),
        LaunchdPlist(label: "job", programArguments: ["/bin/sh", "-c", "cd '/work/app/.venv' && bin/run"]),
        LaunchdPlist(label: "job", programArguments: ["../app/.venv/bin/run"], workingDirectory: "/work/other"),
        LaunchdPlist(label: "job", programArguments: ["npm", "start"], workingDirectory: "/work/app/.venv"),
        LaunchdPlist(label: "job", program: "/usr/bin/true", watchPaths: ["/work/app/.venv/pyvenv.cfg"]),
        LaunchdPlist(label: "job", program: "/usr/bin/true", queueDirectories: ["/work/app/.venv/queue"]),
    ])
    func backgroundJobs(plist: LaunchdPlist) {
        let item = LaunchdItem(domain: .userAgent, plistPath: "/tmp/job.plist", plist: plist)
        let index = PathUseIndex(uses: PathUseIndex.backgroundJobs([item]))
        #expect(index.note(forFolder: "/work/app/.venv") == "Used by the background job job.")
        #expect(index.note(forFolder: "/work/app/node_modules") == nil)
    }

    @Test("Finds a running process by its arguments and by its working folder")
    func runningProcess() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("path-use-\(UUID().uuidString)")
        let folder = root.appendingPathComponent("working")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tail")
        process.arguments = ["-F", root.appendingPathComponent("named/log").path]
        process.currentDirectoryURL = folder
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { process.terminate() }

        let index = PathUseIndex(uses: PathUseIndex.runningProcesses())
        let note = "In use by “tail” (process \(process.processIdentifier))."
        #expect(index.note(forFolder: folder.path) == note)
        #expect(index.note(forFolder: root.appendingPathComponent("named").path) == note)
        #expect(index.note(forFolder: root.appendingPathComponent("other").path) == nil)
    }
}
