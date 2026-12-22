import Darwin
import Foundation
import Testing
@testable import GargantuaCore

@Suite("NativeScanAdapter dependency folders of projects in use")
struct NativeScanAdapterProjectUseTests {
    /// A project last touched 200 days ago, with a dependency folder as old.
    private final class Project {
        let root: URL
        let venv: URL

        init() throws {
            let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            root = temporary.appendingPathComponent("project-use-\(UUID().uuidString)", isDirectory: true)
            venv = root.appendingPathComponent(".venv", isDirectory: true)
            try write("src/main.py")
            try write(".venv/pyvenv.cfg")
            for path in ["src/main.py", "src", ".venv/pyvenv.cfg", ".venv", ""] { age(path) }
        }

        deinit { try? FileManager.default.removeItem(at: root) }

        func write(_ path: String) throws {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: file)
        }

        func age(_ path: String) {
            let old = timeval(tv_sec: Int(Date().timeIntervalSince1970) - 200 * 86_400, tv_usec: 0)
            var times = [old, old]
            #expect(utimes(root.appendingPathComponent(path).path, &times) == 0)
        }

        func adapter(uses: [PathUseIndex.Use] = []) -> NativeScanAdapter {
            let rule = ScanRule(
                id: "python_venv",
                name: "Python virtual environment",
                paths: [venv.path],
                safety: .review,
                confidence: 80,
                explanation: "Installed packages.",
                source: SourceAttribution(name: "test"),
                category: "dev_artifacts",
                tags: ["dependencies"],
                safetyOverrides: [SafetyOverride(condition: "age > 7d", safety: .safe, profiles: ["deep"])]
            )
            let index = PathUseIndex(uses: uses)
            return NativeScanAdapter(rules: [rule], profile: .deep, pathUse: { index })
        }
    }

    @Test("An untouched project's dependencies are safe")
    func untouchedProject() async throws {
        let project = try Project()
        #expect(try await project.adapter().scan().map(\.safety) == [.safe])
    }

    @Test("A recent edit or commit in the project keeps its dependencies at review", arguments: [
        "src/feature/new.py", ".git/logs/HEAD",
    ])
    func activeProject(changed: String) async throws {
        let project = try Project()
        try project.write(changed)
        #expect(try await project.adapter().scan().map(\.safety) == [.review])
    }

    @Test("Reinstalled dependencies elsewhere in the project don't count as work on it")
    func generatedFilesIgnored() async throws {
        let project = try Project()
        try project.write("web/node_modules/left-pad/index.js")
        #expect(try await project.adapter().scan().map(\.safety) == [.safe])
    }

    @Test("Dependencies are at review, with the reason, while something uses the project", arguments: [
        ".venv/bin/python", "",
    ])
    func projectInUse(usedPath: String) async throws {
        let project = try Project()
        let path = project.root.appendingPathComponent(usedPath).path
        let adapter = project.adapter(uses: [.init(path: path, note: "Used by the background job gate.")])

        let result = try #require(try await adapter.scan().first)
        #expect(result.safety == .review)
        #expect(result.explanation == "Installed packages. Used by the background job gate.")
        #expect(adapter.classify(path: project.venv.path)?.safety == .review)
    }
}
