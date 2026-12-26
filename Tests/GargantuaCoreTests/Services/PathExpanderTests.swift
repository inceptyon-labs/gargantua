import Darwin
import Foundation
import Testing
@testable import GargantuaCore

@Suite("PathExpander")
struct PathExpanderTests {

    // MARK: - Fixture helpers

    /// Creates a temporary directory tree under FileManager.temporaryDirectory.
    /// Callers must clean it up; tests do so in deinit via the holder struct.
    private static func makeFixture() throws -> FixtureTree {
        let raw = FileManager.default.temporaryDirectory
            .appendingPathComponent("PathExpanderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
        // macOS /var/folders is a symlink to /private/var/folders. FileManager enumeration
        // returns canonical paths, so resolve the fixture root through realpath so every
        // comparison uses the same /private-prefixed form.
        let root = URL(fileURLWithPath: Self.realpath(raw.path) ?? raw.path, isDirectory: true)
        return FixtureTree(root: root)
    }

    /// Resolve all symlinks via POSIX realpath. Returns nil if the path cannot be resolved.
    private static func realpath(_ path: String) -> String? {
        guard let cstr = Darwin.realpath(path, nil) else { return nil }
        defer { free(cstr) }
        return String(cString: cstr)
    }

    private final class FixtureTree {
        let root: URL

        init(root: URL) {
            self.root = root
        }

        deinit {
            try? FileManager.default.removeItem(at: root)
        }

        @discardableResult
        func makeDir(_ relative: String) throws -> URL {
            let url = root.appendingPathComponent(relative, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }

        @discardableResult
        func makeFile(_ relative: String, contents: String = "x") throws -> URL {
            let url = root.appendingPathComponent(relative)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try contents.write(to: url, atomically: true, encoding: .utf8)
            return url
        }

        @discardableResult
        func makeSymlink(at relative: String, pointingTo target: URL) throws -> URL {
            let url = root.appendingPathComponent(relative)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
            return url
        }
    }

    // MARK: - Literal paths

    @Test("Literal path returns match when it exists")
    func literalPathMatches() throws {
        let fixture = try Self.makeFixture()
        try fixture.makeDir("existing")
        let pattern = fixture.root.appendingPathComponent("existing").path

        let result = PathExpander().expand(pattern: pattern, roots: [])
        #expect(result.paths == [pattern])
        #expect(result.hitCap == false)
    }

    @Test("Literal path returns empty when missing")
    func literalPathAbsent() {
        let missing = "/tmp/definitely-does-not-exist-\(UUID().uuidString)"
        let result = PathExpander().expand(pattern: missing, roots: [])
        #expect(result.paths.isEmpty)
    }

    @Test("A cancelled task stops walking without reporting a cap")
    func cancelledWalkStops() async throws {
        let fixture = try Self.makeFixture()
        for index in 0 ..< 20 {
            try fixture.makeFile("tree/dir\(index)/file.txt")
        }
        let pattern = fixture.root.appendingPathComponent("tree/**/file.txt").path

        let result = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return PathExpander().expand(pattern: pattern, roots: [])
        }.value

        #expect(result.paths.isEmpty)
        #expect(result.hitCap == false)
    }

    @Test("Recursive pattern reaches render files inside nested Final Cut libraries")
    func finalCutLibraryRenderFiles() throws {
        let fixture = try Self.makeFixture()
        let top = try fixture.makeDir("Movies/Show.fcpbundle/1-18-26/Render Files/High Quality Media")
        let nested = try fixture.makeDir("Movies/Clients/Acme.fcpbundle/Event A/Render Files/High Quality Media")
        try fixture.makeDir("Movies/Show.fcpbundle/1-18-26/Original Media")

        let pattern = fixture.root
            .appendingPathComponent("Movies/**/*.fcpbundle/*/Render Files/High Quality Media").path
        let result = PathExpander().expand(pattern: pattern, roots: [])

        #expect(result.paths == [nested.path, top.path].sorted())
    }

    // MARK: - Single-segment wildcards

    @Test("Single-segment wildcard matches immediate children")
    func singleSegmentWildcard() throws {
        let fixture = try Self.makeFixture()
        try fixture.makeDir("profiles/abc/cache2")
        try fixture.makeDir("profiles/def/cache2")
        try fixture.makeDir("profiles/xyz/other")

        let pattern = fixture.root.appendingPathComponent("profiles/*/cache2").path
        let result = PathExpander().expand(pattern: pattern, roots: [])

        let expected: Set<String> = [
            fixture.root.appendingPathComponent("profiles/abc/cache2").path,
            fixture.root.appendingPathComponent("profiles/def/cache2").path,
        ]
        #expect(Set(result.paths) == expected)
    }

    @Test("Wildcard with prefix matches substring of filename")
    func wildcardPrefixMatch() throws {
        let fixture = try Self.makeFixture()
        try fixture.makeDir("homebrew-abc")
        try fixture.makeDir("homebrew-xyz")
        try fixture.makeDir("other-thing")

        let pattern = fixture.root.appendingPathComponent("homebrew-*").path
        let result = PathExpander().expand(pattern: pattern, roots: [])

        let expected: Set<String> = [
            fixture.root.appendingPathComponent("homebrew-abc").path,
            fixture.root.appendingPathComponent("homebrew-xyz").path,
        ]
        #expect(Set(result.paths) == expected)
    }

    // MARK: - Recursive **

    @Test("**/segment finds nested matches from roots")
    func recursiveFromRoots() throws {
        let fixture = try Self.makeFixture()
        try fixture.makeDir("a/node_modules")
        try fixture.makeDir("a/b/c/node_modules")
        try fixture.makeDir("d/other")

        let result = PathExpander().expand(pattern: "**/node_modules", roots: [fixture.root])

        let expected: Set<String> = [
            fixture.root.appendingPathComponent("a/node_modules").path,
            fixture.root.appendingPathComponent("a/b/c/node_modules").path,
        ]
        #expect(Set(result.paths) == expected)
    }

    @Test("prefix/**/segment walks only within the prefix")
    func recursiveWithinPrefix() throws {
        let fixture = try Self.makeFixture()
        try fixture.makeDir("projects/alpha/target")
        try fixture.makeDir("projects/beta/build/target")
        try fixture.makeDir("downloads/target")

        let pattern = fixture.root.appendingPathComponent("projects/**/target").path
        let result = PathExpander().expand(pattern: pattern, roots: [])

        let expected: Set<String> = [
            fixture.root.appendingPathComponent("projects/alpha/target").path,
            fixture.root.appendingPathComponent("projects/beta/build/target").path,
        ]
        #expect(Set(result.paths) == expected)
    }

    @Test("recursive hidden-directory patterns descend hidden ancestors only when requested")
    func recursiveHiddenDirectoryPatterns() throws {
        let fixture = try Self.makeFixture()
        try fixture.makeDir(".workspace/project/.venv")
        try fixture.makeDir(".workspace/project/node_modules")
        try fixture.makeDir("visible/.tox")

        let hiddenResult = PathExpander().expand(pattern: "**/.venv", roots: [fixture.root])
        let nonHiddenResult = PathExpander().expand(pattern: "**/node_modules", roots: [fixture.root])
        let toxResult = PathExpander().expand(pattern: "**/.tox", roots: [fixture.root])

        #expect(hiddenResult.paths == [
            fixture.root.appendingPathComponent(".workspace/project/.venv").path,
        ])
        #expect(nonHiddenResult.paths.isEmpty)
        #expect(toxResult.paths == [
            fixture.root.appendingPathComponent("visible/.tox").path,
        ])
    }

    // MARK: - Limits

    @Test("Depth cap stops descent and marks hitCap")
    func depthCap() throws {
        let fixture = try Self.makeFixture()
        // Nest node_modules 6 levels deep
        try fixture.makeDir("l1/l2/l3/l4/l5/l6/node_modules")

        let limits = PathExpander.Limits(maxDepth: 3, maxEntries: 100_000, timeBudget: 30)
        let result = PathExpander(limits: limits).expand(pattern: "**/node_modules", roots: [fixture.root])

        #expect(result.paths.isEmpty)
        #expect(result.hitCap == true)
        #expect(result.capReason == "depth")
    }

    @Test("Entry cap stops enumeration and marks hitCap")
    func entryCap() throws {
        let fixture = try Self.makeFixture()
        for i in 0 ..< 50 {
            try fixture.makeDir("dir\(i)")
        }

        let limits = PathExpander.Limits(maxDepth: 8, maxEntries: 10, timeBudget: 30)
        let result = PathExpander(limits: limits).expand(pattern: "**/whatever", roots: [fixture.root])

        #expect(result.hitCap == true)
        #expect(result.capReason == "entries")
    }

    @Test("Depth cap is branch-local — sibling matches are still found after one branch hits cap")
    func depthCapDoesNotAbortSiblingBranches() throws {
        let fixture = try Self.makeFixture()
        // One project nested deeper than the cap; another with a shallow match that
        // must still be found after the deep branch returns from the cap.
        try fixture.makeDir("deep/a/b/c/d/e/f/g/h")
        try fixture.makeDir("shallow/node_modules")

        let limits = PathExpander.Limits(maxDepth: 3, maxEntries: 100_000, timeBudget: 30)
        let result = PathExpander(limits: limits).expand(pattern: "**/node_modules", roots: [fixture.root])

        // Pre-fix: walking `deep/...` would fire the depth cap globally, aborting
        // the entire walk and leaving `shallow/node_modules` unfound.
        #expect(result.paths == [fixture.root.appendingPathComponent("shallow/node_modules").path])
        #expect(result.hitCap == true)
        #expect(result.capReason == "depth")
    }

    @Test("One large project doesn't use up the search before the others are reached")
    func largeProjectDoesNotStarveOthers() throws {
        let fixture = try Self.makeFixture()
        // Any two of these fill the budget, so listing order can't decide the result.
        // Two roots, because the budget covers both.
        for project in ["one/a", "one/b", "two/c", "two/d"] {
            try fixture.makeDir("\(project)/target")
            for i in 0 ..< 60 {
                try fixture.makeFile("\(project)/src/deep/file\(i)")
            }
        }

        let limits = PathExpander.Limits(maxDepth: 8, maxEntries: 100, timeBudget: 30)
        let roots = ["one", "two"].map { fixture.root.appendingPathComponent($0) }
        let result = PathExpander(limits: limits).expand(pattern: "**/target", roots: roots)

        #expect(result.paths == ["one/a", "one/b", "two/c", "two/d"].map {
            fixture.root.appendingPathComponent("\($0)/target").path
        })
        #expect(result.capReason == "entries")
    }

    @Test("A matched directory isn't searched for more matches")
    func matchedDirectoryIsNotSearched() throws {
        let fixture = try Self.makeFixture()
        for i in 0 ..< 60 {
            try fixture.makeFile("app/target/debug/file\(i)")
        }
        try fixture.makeDir("app/target/debug/target")

        let limits = PathExpander.Limits(maxDepth: 8, maxEntries: 20, timeBudget: 30)
        let result = PathExpander(limits: limits).expand(pattern: "**/target", roots: [fixture.root])

        #expect(result.paths == [fixture.root.appendingPathComponent("app/target").path])
        #expect(result.hitCap == false)
    }

    @Test("Running out of entries replaces an earlier depth reason")
    func entriesReasonReplacesDepth() throws {
        let fixture = try Self.makeFixture()
        // Each directory reaches the depth cap; together they exceed the entry cap.
        for dir in 0 ..< 5 {
            try fixture.makeDir("dir\(dir)/child")
            for i in 0 ..< 30 {
                try fixture.makeFile("dir\(dir)/file\(i)")
            }
        }

        let limits = PathExpander.Limits(maxDepth: 2, maxEntries: 100, timeBudget: 30)
        let expander = PathExpander(limits: limits)
        let result = expander.expand(pattern: "*/*/missing", roots: [fixture.root])

        #expect(result.hitCap == true)
        #expect(result.capReason == "entries")
    }

    @Test("Recursive descent prunes well-known dependency dirs to preserve entries budget")
    func recursivePruneSkipsDependencyDirs() throws {
        let fixture = try Self.makeFixture()
        // node_modules is on the prune list — its deep contents should not consume
        // entries while we're searching for an unrelated leaf.
        try fixture.makeDir("project-a/node_modules/dep1/sub1/sub2/sub3")
        try fixture.makeDir("project-a/node_modules/dep2/sub1/sub2/sub3")
        try fixture.makeDir("project-b/.next/cache")

        // entries=8 is enough to enumerate a few project roots but would be quickly
        // exhausted if we descended into node_modules. With pruning, we skip past
        // and find project-b/.next/cache.
        let limits = PathExpander.Limits(maxDepth: 8, maxEntries: 8, timeBudget: 30)
        let result = PathExpander(limits: limits).expand(pattern: "**/.next/cache", roots: [fixture.root])

        #expect(result.paths == [fixture.root.appendingPathComponent("project-b/.next/cache").path])
    }

    @Test("Recursive descent does not prune a dir when the pattern names it")
    func recursivePruneRespectsPatternSegments() throws {
        let fixture = try Self.makeFixture()
        try fixture.makeDir("project/node_modules/.vite")

        // Pattern explicitly references node_modules, so the walker must descend
        // into it instead of pruning.
        let result = PathExpander().expand(pattern: "**/node_modules/.vite", roots: [fixture.root])

        #expect(result.paths == [fixture.root.appendingPathComponent("project/node_modules/.vite").path])
    }

    // MARK: - Symlinks

    @Test("Symlinked directories are skipped during recursive walk")
    func symlinksSkipped() throws {
        let fixture = try Self.makeFixture()
        try fixture.makeDir("real/node_modules")
        let target = try fixture.makeDir("elsewhere/node_modules")
        try fixture.makeSymlink(at: "linked-nm", pointingTo: target)

        let result = PathExpander().expand(pattern: "**/node_modules", roots: [fixture.root])

        // The symlink itself should NOT be reported; the real path under "real/" should.
        let paths = Set(result.paths)
        #expect(paths.contains(fixture.root.appendingPathComponent("real/node_modules").path))
        #expect(paths.contains(fixture.root.appendingPathComponent("elsewhere/node_modules").path))
        #expect(paths.contains(fixture.root.appendingPathComponent("linked-nm").path) == false)
    }

    @Test("A symlinked folder in the middle of a pattern is not walked through")
    func symlinkedMiddleSegmentSkipped() throws {
        let fixture = try Self.makeFixture()
        let outside = try fixture.makeDir("outside")
        try fixture.makeDir("outside/build")
        try fixture.makeDir("roots/real/.aws-sam/build")
        try fixture.makeDir("roots/cloned")
        try fixture.makeSymlink(at: "roots/cloned/.aws-sam", pointingTo: outside)
        let root = fixture.root.appendingPathComponent("roots")

        let result = PathExpander().expand(pattern: "**/.aws-sam/build", roots: [root])

        #expect(result.paths == [root.appendingPathComponent("real/.aws-sam/build").path])
    }

    // MARK: - fnmatch

    @Test("fnmatch handles prefix, suffix, contains, and pure *")
    func fnmatchCases() {
        #expect(PathExpander.fnmatch(pattern: "*", name: "anything") == true)
        #expect(PathExpander.fnmatch(pattern: "*", name: "") == true)

        #expect(PathExpander.fnmatch(pattern: "homebrew-*", name: "homebrew-abc") == true)
        #expect(PathExpander.fnmatch(pattern: "homebrew-*", name: "notbrew-abc") == false)

        #expect(PathExpander.fnmatch(pattern: "*.dmg", name: "installer.dmg") == true)
        #expect(PathExpander.fnmatch(pattern: "*.dmg", name: "installer.pkg") == false)

        #expect(PathExpander.fnmatch(pattern: "foo*bar", name: "foo-XYZ-bar") == true)
        #expect(PathExpander.fnmatch(pattern: "foo*bar", name: "fooXYZbaz") == false)

        #expect(PathExpander.fnmatch(pattern: "exact", name: "exact") == true)
        #expect(PathExpander.fnmatch(pattern: "exact", name: "exactly") == false)
    }
}
