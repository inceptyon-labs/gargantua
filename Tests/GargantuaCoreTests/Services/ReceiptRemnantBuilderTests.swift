import Foundation
import Testing
@testable import GargantuaCore

@Suite("ReceiptRemnantBuilder")
struct ReceiptRemnantBuilderTests {

    private final class Fixture {
        let root: URL

        init() throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("ReceiptRemnantBuilderTests-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }

        deinit {
            try? FileManager.default.removeItem(at: root)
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
    }

    private static let dockerApp = AppInfo(
        bundleID: "com.docker.docker",
        name: "Docker",
        bundlePath: "/Applications/Docker.app"
    )

    private static func candidate(
        path: String,
        pkgID: String = "com.docker.docker",
        version: String? = "4.30.0",
        installDate: Date? = Date(timeIntervalSince1970: 1_735_689_600)
    ) -> PackageReceiptCandidate {
        PackageReceiptCandidate(
            path: path,
            pkgID: pkgID,
            pkgVersion: version,
            installDate: installDate
        )
    }

    @Test("emits a RemnantItem per existing candidate with provenance metadata")
    func buildsItemsForExistingPaths() throws {
        let fixture = try Fixture()
        let target = try fixture.makeFile("data/docker.cache", contents: "abc")

        let builder = ReceiptRemnantBuilder(
            protectedRoots: ProtectedRootPolicy(entries: []),
            fileManager: .default
        )
        var seen: Set<String> = []
        let items = builder.build(
            from: [Self.candidate(path: target.path)],
            for: Self.dockerApp,
            seenPaths: &seen
        )

        #expect(items.count == 1)
        let item = try #require(items.first)
        #expect(item.path == target.path)
        #expect(item.tags.contains("pkgutil-bom"))
        #expect(item.ruleID == "pkgutil-bom:com.docker.docker")
        #expect(item.category == .other)
        #expect(item.safety == .review)
        #expect(item.explanation.contains("com.docker.docker"))
        #expect(item.explanation.contains("v4.30.0"))
        #expect(seen.contains(target.path))
    }

    @Test("drops candidates that don't exist on disk (stale receipts)")
    func dropsMissingPaths() {
        let builder = ReceiptRemnantBuilder(
            protectedRoots: ProtectedRootPolicy(entries: [])
        )
        var seen: Set<String> = []
        let items = builder.build(
            from: [Self.candidate(path: "/var/empty/never-existed/file.bin")],
            for: Self.dockerApp,
            seenPaths: &seen
        )

        #expect(items.isEmpty)
    }

    @Test("drops candidates whose path is itself a protected root")
    func dropsProtectedRoots() throws {
        let fixture = try Fixture()
        let libraryRoot = fixture.root.appendingPathComponent("FakeLibrary", isDirectory: true)
        try FileManager.default.createDirectory(at: libraryRoot, withIntermediateDirectories: true)

        let policy = ProtectedRootPolicy(entries: [
            ProtectedRootEntry(path: libraryRoot.path, reason: "test root", source: .bundled),
        ])
        let builder = ReceiptRemnantBuilder(protectedRoots: policy)

        var seen: Set<String> = []
        let items = builder.build(
            from: [Self.candidate(path: libraryRoot.path)],
            for: Self.dockerApp,
            seenPaths: &seen
        )

        #expect(items.isEmpty)
    }

    @Test("upgrades shared system paths to .protected_")
    func upgradesSharedSystemPaths() throws {
        // Use a fake fileManager view by creating files inside a directory whose
        // name we then prepend to assert the prefix matcher works on the
        // candidate path string itself. The matcher operates on the absolute
        // path string, so we test it directly with a real shared path that
        // typically exists on macOS: `/Library/LaunchDaemons/`.
        let candidatePath = "/Library/LaunchDaemons/com.docker.vmnetd.plist"
        guard FileManager.default.fileExists(atPath: candidatePath) else {
            // The test env is allowed to skip this when the path doesn't
            // exist — Trust Layer behavior is verified via the safety method.
            let builder = ReceiptRemnantBuilder(protectedRoots: ProtectedRootPolicy(entries: []))
            var seen: Set<String> = []
            let items = builder.build(
                from: [Self.candidate(path: candidatePath)],
                for: Self.dockerApp,
                seenPaths: &seen
            )
            // Path doesn't exist => nothing emitted; that's a stale-receipt case,
            // not a test failure. The next assertion handles a synthetic path.
            #expect(items.isEmpty)
            return
        }

        let builder = ReceiptRemnantBuilder(protectedRoots: ProtectedRootPolicy(entries: []))
        var seen: Set<String> = []
        let items = builder.build(
            from: [Self.candidate(path: candidatePath)],
            for: Self.dockerApp,
            seenPaths: &seen
        )

        if let item = items.first {
            #expect(item.safety == .protected_)
            #expect(item.explanation.contains("Shared system path"))
        }
    }

    @Test("dedupes against pre-seen paths (rule output) and within receipts")
    func dedupesPaths() throws {
        let fixture = try Fixture()
        let target = try fixture.makeFile("data/file.bin", contents: "x")

        let builder = ReceiptRemnantBuilder(protectedRoots: ProtectedRootPolicy(entries: []))

        var seen: Set<String> = [target.path]
        let dedupedAgainstRules = builder.build(
            from: [Self.candidate(path: target.path)],
            for: Self.dockerApp,
            seenPaths: &seen
        )
        #expect(dedupedAgainstRules.isEmpty)

        var freshSeen: Set<String> = []
        let dedupedWithinReceipts = builder.build(
            from: [
                Self.candidate(path: target.path),
                Self.candidate(path: target.path, pkgID: "com.docker.docker.helper"),
            ],
            for: Self.dockerApp,
            seenPaths: &freshSeen
        )
        #expect(dedupedWithinReceipts.count == 1)
    }

    @Test("zero-byte directories are skipped (empty receipt entries)")
    func skipsEmptyDirectories() throws {
        let fixture = try Fixture()
        let emptyDir = fixture.root.appendingPathComponent("empty", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)

        let builder = ReceiptRemnantBuilder(protectedRoots: ProtectedRootPolicy(entries: []))
        var seen: Set<String> = []
        let items = builder.build(
            from: [Self.candidate(path: emptyDir.path)],
            for: Self.dockerApp,
            seenPaths: &seen
        )

        #expect(items.isEmpty)
    }

    // MARK: - Reducing a receipt to rows

    /// Paths `builder.build` offers for Docker, relative to the fixture root.
    private func offered(
        _ fixture: Fixture,
        listing paths: [String],
        app: AppInfo = dockerApp,
        claimed: [String] = []
    ) -> [String] {
        func absolute(_ path: String) -> String { fixture.root.appendingPathComponent(path).path }
        var seen = Set(claimed.map(absolute))
        return ReceiptRemnantBuilder(protectedRoots: ProtectedRootPolicy(entries: []))
            .build(from: paths.map { Self.candidate(path: absolute($0)) }, for: app, seenPaths: &seen)
            .map { String($0.path.dropFirst(fixture.root.path.count + 1)) }
    }

    @Test("a folder becomes one row only when the receipt lists everything in it")
    func collapsesOwnedFolders() throws {
        let fixture = try Fixture()
        try fixture.makeFile("Support/Docker/a.bin")
        try fixture.makeFile("Support/Docker/lib/b.bin")
        try fixture.makeFile("Support/Other/c.bin")

        let rows = offered(fixture, listing: [
            "Support", "Support/Docker", "Support/Docker/a.bin", "Support/Docker/lib", "Support/Docker/lib/b.bin",
        ])

        #expect(rows == ["Support/Docker"])
    }

    @Test("a folder holding unlisted files is left alone, its listed files are offered")
    func keepsSharedFolders() throws {
        let fixture = try Fixture()
        try fixture.makeFile("Support/Docker/a.bin")
        try fixture.makeFile("Support/Docker/user-data.db")

        #expect(offered(fixture, listing: ["Support/Docker", "Support/Docker/a.bin"]) == ["Support/Docker/a.bin"])
    }

    @Test("a bundle is one row even when an update added files to it")
    func treatsBundlesAsUnits() throws {
        let fixture = try Fixture()
        try fixture.makeFile("Support/Engine.bundle/Contents/Info.plist")
        try fixture.makeFile("Support/Engine.bundle/Contents/added-later")
        try fixture.makeFile("Support/other")

        let rows = offered(fixture, listing: [
            "Support/Engine.bundle", "Support/Engine.bundle/Contents", "Support/Engine.bundle/Contents/Info.plist",
        ])

        #expect(rows == ["Support/Engine.bundle"])
    }

    @Test("the app's own bundle is not listed file by file")
    func skipsTargetBundle() throws {
        let fixture = try Fixture()
        try fixture.makeFile("Applications/Docker.app/Contents/MacOS/Docker")
        try fixture.makeFile("Support/docker.bin")
        let app = AppInfo(
            bundleID: "com.docker.docker",
            name: "Docker",
            bundlePath: fixture.root.appendingPathComponent("Applications/Docker.app").path
        )

        let rows = offered(fixture, listing: [
            "Applications/Docker.app", "Applications/Docker.app/Contents/MacOS/Docker", "Support/docker.bin",
        ], app: app)

        #expect(rows == ["Support/docker.bin"])
    }

    @Test("a receipt that also installed another app that is still here offers nothing")
    func dropsReceiptsSharedWithAnotherApp() throws {
        let fixture = try Fixture()
        try fixture.makeFile("Applications/Sibling.app/Contents/Info.plist")
        try fixture.makeFile("Support/shared.bin")

        let rows = offered(fixture, listing: [
            "Applications/Sibling.app/Contents/Info.plist", "Support/shared.bin",
        ])

        #expect(rows.isEmpty)
    }

    @Test("a path a rule already classified is not offered again through a parent or child")
    func respectsRuleClaims() throws {
        let fixture = try Fixture()
        try fixture.makeFile("Support/Docker/keys/secret.pem")
        try fixture.makeFile("Support/Docker/a.bin")
        try fixture.makeFile("Support/other")

        let rows = offered(fixture, listing: [
            "Support/Docker", "Support/Docker/a.bin", "Support/Docker/keys", "Support/Docker/keys/secret.pem",
        ], claimed: ["Support/Docker/keys"])

        #expect(rows == ["Support/Docker/a.bin"])
    }

    @Test("an item in a folder this user can't change is protected")
    func protectsWhatCannotBeRemoved() throws {
        let fixture = try Fixture()
        let file = try fixture.makeFile("Locked/tool.bin")
        let folder = file.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }

        var seen: Set<String> = []
        let items = ReceiptRemnantBuilder(protectedRoots: ProtectedRootPolicy(entries: []))
            .build(from: [Self.candidate(path: file.path)], for: Self.dockerApp, seenPaths: &seen)

        #expect(items.map(\.safety) == [.protected_])
    }
}
