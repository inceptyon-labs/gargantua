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

    @Test("Finds the paths a background job names", arguments: [
        LaunchdPlist(label: "job", program: "/work/app/.venv/bin/run"),
        LaunchdPlist(label: "job", programArguments: ["/usr/bin/op", "run", "--", "/work/app/.venv/bin/run", "gate"]),
        LaunchdPlist(label: "job", programArguments: ["/usr/bin/tool", "--python=/work/app/.venv/bin/python"]),
        LaunchdPlist(label: "job", programArguments: ["/bin/sh", "-c", "cd '/work/app/.venv' && bin/run"]),
        LaunchdPlist(label: "job", programArguments: ["../app/.venv/bin/run"], workingDirectory: "/work/other"),
        LaunchdPlist(label: "job", programArguments: ["npm", "start"], workingDirectory: "/work/app/.venv"),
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
