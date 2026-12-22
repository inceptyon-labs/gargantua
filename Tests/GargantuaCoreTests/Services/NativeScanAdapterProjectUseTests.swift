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

        var rule: ScanRule {
            ScanRule(
                id: "python_venv",
                name: "Python virtual environment",
                paths: [venv.path],
                safety: .review,
                confidence: 80,
                explanation: "Installed packages.",
                source: SourceAttribution(name: "test"),
                category: "dev_artifacts",
                tags: ["dependencies"],
                safetyOverrides: [SafetyOverride(condition: "age > 7d", safety: .safe, confidence: 90, profiles: ["deep"])]
            )
        }

        func adapter(uses: [PathUseIndex.Use] = []) -> NativeScanAdapter {
            let rule = rule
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
        "src/feature/new.py", ".github/workflows/ci.yml", ".git/logs/HEAD",
    ])
    func activeProject(changed: String) async throws {
        let project = try Project()
        try project.write(changed)
        #expect(try await project.adapter().scan().map(\.safety) == [.review])
    }

    @Test("Generated files in the project don't count as work on it", arguments: [
        "web/node_modules/left-pad/index.js", ".next/trace", ".git/FETCH_HEAD", ".DS_Store",
    ])
    func generatedFilesIgnored(changed: String) async throws {
        let project = try Project()
        try project.write(changed)
        #expect(try await project.adapter().scan().map(\.safety) == [.safe])
    }

    @Test("Dependencies stay at review when part of the project can't be read")
    func unreadableProject() async throws {
        let project = try Project()
        try project.write("private/notes.txt")
        project.age("private/notes.txt")
        let folder = project.root.appendingPathComponent("private").path
        #expect(chmod(folder, 0) == 0)
        defer { chmod(folder, 0o700) }
        #expect(try await project.adapter().scan().map(\.safety) == [.review])
    }

    @Test("A project too large to check has no known last activity")
    func hugeProject() throws {
        let project = try Project()
        func activity(maxEntries: Int) -> Date? {
            NativeScanAdapter.lastActivity(
                of: project.venv.path, rule: project.rule, own: .distantPast, now: Date(), maxEntries: maxEntries
            )
        }
        #expect(activity(maxEntries: 1) == nil)
        #expect(activity(maxEntries: 100) != nil)
    }

    @Test("Follows a worktree's .git file to its last commit, without reading an oversized one", arguments: [
        (0, SafetyLevel.review), (10_000, .safe),
    ])
    func worktree(padding: Int, expected: SafetyLevel) async throws {
        let project = try Project()
        try project.write(".cache/worktree/logs/HEAD")
        let link = "gitdir: .cache/worktree\n" + String(repeating: "\n", count: padding)
        try Data(link.utf8).write(to: project.root.appendingPathComponent(".git"))
        project.age(".git")
        #expect(try await project.adapter().scan().map(\.safety) == [expected])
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
        #expect(result.confidence == 80)
        #expect(adapter.classify(path: project.venv.path)?.safety == .review)
    }
}
