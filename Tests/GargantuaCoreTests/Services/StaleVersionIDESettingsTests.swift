import Foundation
import Testing
@testable import GargantuaCore

@Suite("StaleVersionScanAdapter IDE settings")
struct StaleVersionIDESettingsTests {

    static func makeFixture() throws -> FixtureTree {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("StaleVersionIDESettingsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return FixtureTree(root: root)
    }

    static func family(root: URL, prefix: String? = nil) -> StaleVersionFamilyDefinition {
        StaleVersionFamilyDefinition(
            id: prefix == nil ? "jetbrains-ide-settings" : "android-studio-settings",
            productName: "IDE settings",
            sourceName: "JetBrains",
            roots: [root],
            style: .versionedProductFolders(productPrefix: prefix),
            keepLatest: 1,
            tags: ["developer", "stale_versions"]
        )
    }

    static func scan(
        _ families: [StaleVersionFamilyDefinition],
        installed: Set<String>,
        policy: StaleVersionRetentionPolicy = StaleVersionRetentionPolicy()
    ) async throws -> [ScanResult] {
        let adapter = StaleVersionScanAdapter(
            families: families,
            policy: policy,
            categories: ["dev_artifacts"],
            installedIDEDataDirectories: { installed }
        )
        return try await adapter.scan(progress: nil)
    }

    @Test("installed product keeps its installed and newest folders, offers older ones")
    func installedOffersOlder() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        for name in ["IdeaIC2020.3", "IdeaIC2021.3", "IdeaIC2022.3"] {
            try fixture.makeVersion("JetBrains/\(name)")
        }

        let results = try await Self.scan([Self.family(root: root)], installed: ["IdeaIC2022.3"])

        #expect(results.map(\.name) == [
            "IntelliJ IDEA Community — 2021.3",
            "IntelliJ IDEA Community — 2020.3",
        ])
        #expect(results.allSatisfy { $0.explanation.contains("is installed") })
    }

    @Test("downgrade keeps the installed older version and offers only older folders")
    func downgrade() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        for name in ["IdeaIC2020.3", "IdeaIC2021.3", "IdeaIC2022.3"] {
            try fixture.makeVersion("JetBrains/\(name)")
        }

        let results = try await Self.scan([Self.family(root: root)], installed: ["IdeaIC2021.3"])

        #expect(results.map(\.name) == ["IntelliJ IDEA Community — 2020.3"])
    }

    @Test("Android Studio keeps the newest folder when the installed version has no folder yet")
    func androidStudio() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("Google")
        try fixture.makeVersion("Google/AndroidStudio2025.2.1")
        try fixture.makeVersion("Google/AndroidStudio2025.3.4")

        let results = try await Self.scan(
            [Self.family(root: root, prefix: "AndroidStudio")],
            installed: ["AndroidStudio2026.2.2"]
        )

        #expect(results.map(\.name) == ["Android Studio — 2025.2.1"])
        let text = try #require(results.first).explanation
        #expect(text.contains("2026.2.2 is installed"))
        #expect(text.contains("2025.3.4 settings folder is kept"))
        #expect(!text.contains("imported"))
    }

    @Test("products with no installed app are all offered")
    func nothingInstalled() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        try fixture.makeVersion("JetBrains/GoLand2021.1")
        try fixture.makeVersion("JetBrains/IntelliJIdea2021.1")
        try fixture.age("JetBrains/GoLand2021.1")
        try fixture.age("JetBrains/IntelliJIdea2021.1")

        let results = try await Self.scan([Self.family(root: root)], installed: [])

        #expect(results.count == 2)
        let goLand = try #require(results.first { $0.name.hasPrefix("GoLand") })
        #expect(goLand.explanation.contains("No GoLand app is installed"))
        #expect(goLand.explanation.contains("settings and plugins"))
    }

    @Test("non-versioned siblings and files are ignored")
    func skipsNonVersioned() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        for name in ["consentOptions", "Goland", "Toolbox/apps", "bl", "crl"] {
            try fixture.makeVersion("JetBrains/\(name)")
        }
        try Data(repeating: 1, count: 64).write(to: root.appendingPathComponent("IdeaIC2019.1"))

        let results = try await Self.scan([Self.family(root: root)], installed: [])

        #expect(results.isEmpty)
    }

    @Test("Android Studio prefix ignores other Google folders")
    func prefixFilter() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("Google")
        for name in ["Chrome", "Foo2024.1", "AndroidStudio2024.1"] {
            try fixture.makeVersion("Google/\(name)")
        }
        try fixture.age("Google/AndroidStudio2024.1")

        let results = try await Self.scan([Self.family(root: root, prefix: "AndroidStudio")], installed: [])

        #expect(results.map(\.name) == ["Android Studio — 2024.1"])
    }

    @Test("pinned paths are never offered")
    func pinned() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        let pinned = try fixture.makeVersion("JetBrains/GoLand2021.1")
        try fixture.makeVersion("JetBrains/GoLand2022.1")
        try fixture.age("JetBrains/GoLand2021.1")
        try fixture.age("JetBrains/GoLand2022.1")

        let results = try await Self.scan(
            [Self.family(root: root)],
            installed: [],
            policy: StaleVersionRetentionPolicy(pinnedPaths: [pinned.path])
        )

        #expect(results.map(\.name) == ["GoLand — 2022.1"])
    }

    @Test("installed names are not computed when no family uses the style")
    func lazyInstalledNames() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("Xcode")
        try fixture.makeVersion("Xcode/17.0")
        let calls = CallCounter()
        let family = StaleVersionFamilyDefinition(
            id: "x", productName: "X", sourceName: "X", roots: [root],
            style: .immediateChildren, keepLatest: 1, tags: ["stale_versions"]
        )
        let adapter = StaleVersionScanAdapter(
            families: [family],
            installedIDEDataDirectories: { calls.increment(); return [] }
        )

        _ = adapter.discoverGroups()

        #expect(calls.total == 0)
    }

    @Test("installed names are not computed when no versioned folders exist")
    func lazyWithoutFolders() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        try fixture.makeVersion("JetBrains/consentOptions")
        let calls = CallCounter()
        let adapter = StaleVersionScanAdapter(
            families: [Self.family(root: root), Self.family(root: root, prefix: "AndroidStudio")],
            installedIDEDataDirectories: { calls.increment(); return [] }
        )

        _ = adapter.discoverGroups()

        #expect(calls.total == 0)
    }

    final class CallCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var total: Int { lock.withLock { value } }
        func increment() { lock.withLock { value += 1 } }
    }

    final class FixtureTree {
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
        func makeVersion(_ relative: String) throws -> URL {
            let url = try makeDir(relative)
            try Data(repeating: 0x1, count: 128).write(to: url.appendingPathComponent("payload.bin"))
            return url
        }

        /// Sets the folder's and its `options` subfolder's mtime; call after creating contents.
        @discardableResult
        func age(_ relative: String, days: Int = 120) throws -> URL {
            let url = root.appendingPathComponent(relative, isDirectory: true)
            let date = Date().addingTimeInterval(-Double(days) * 86400)
            for target in [url, url.appendingPathComponent("options", isDirectory: true)]
                where FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: target.path)
            }
            return url
        }
    }
}
