import Foundation
import Testing
@testable import GargantuaCore

extension StaleVersionIDESettingsTests {
    @Test("installed product with a pinned older folder does not offer the pinned one")
    func installedPinned() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        let pinned = try fixture.makeVersion("JetBrains/IdeaIC2020.3")
        try fixture.makeVersion("JetBrains/IdeaIC2021.3")
        try fixture.makeVersion("JetBrains/IdeaIC2022.3")

        let results = try await Self.scan(
            [Self.family(root: root)],
            installed: ["IdeaIC2022.3"],
            policy: StaleVersionRetentionPolicy(pinnedPaths: [pinned.path])
        )

        #expect(results.map(\.name) == ["IntelliJ IDEA Community — 2021.3"])
    }

    @Test("several installed versions use plural wording")
    func pluralInstalled() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("Google")
        try fixture.makeVersion("Google/AndroidStudio2024.1")
        try fixture.makeVersion("Google/AndroidStudio2025.3.4")

        let results = try await Self.scan(
            [Self.family(root: root, prefix: "AndroidStudio")],
            installed: ["AndroidStudio2026.1.1", "AndroidStudio2026.2.2"]
        )

        let text = try #require(results.first).explanation
        #expect(text.contains("2026.1.1, 2026.2.2 are installed"))
    }

    @Test("uninstalled product keeps a recently modified newest folder")
    func recentNewestKept() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        try fixture.makeVersion("JetBrains/GoLand2021.1")
        try fixture.makeVersion("JetBrains/GoLand2022.1")
        try fixture.age("JetBrains/GoLand2021.1")

        let results = try await Self.scan([Self.family(root: root)], installed: [])

        #expect(results.map(\.name) == ["GoLand — 2021.1"])
    }

    @Test("uninstalled product keeps a newest folder whose options folder changed recently")
    func recentOptionsKept() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        try fixture.makeVersion("JetBrains/GoLand2021.1")
        try fixture.makeVersion("JetBrains/GoLand2022.1")
        try fixture.makeDir("JetBrains/GoLand2022.1/options")
        try fixture.age("JetBrains/GoLand2021.1")
        try fixture.age("JetBrains/GoLand2022.1")
        let options = root.appendingPathComponent("GoLand2022.1/options")
        try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: options.path)

        let results = try await Self.scan([Self.family(root: root)], installed: [])

        #expect(results.map(\.name) == ["GoLand — 2021.1"])
    }

    @Test("uninstalled product with only old folders offers all of them")
    func allAgedOffered() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        for name in ["GoLand2021.1", "GoLand2022.1"] {
            try fixture.makeVersion("JetBrains/\(name)")
            try fixture.age("JetBrains/\(name)")
        }

        let results = try await Self.scan([Self.family(root: root)], installed: [])

        #expect(results.count == 2)
    }

    @Test("IdeaIC folders follow the unified IntelliJIdea installation")
    func renamedProductInstalled() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        for name in ["IdeaIC2025.2", "IdeaIC2024.1"] {
            try fixture.makeVersion("JetBrains/\(name)")
            try fixture.age("JetBrains/\(name)")
        }

        let results = try await Self.scan([Self.family(root: root)], installed: ["IntelliJIdea2025.3"])

        #expect(results.map(\.name) == ["IntelliJ IDEA Community — 2024.1"])
    }

    @Test("renamed products with nothing installed are all offered")
    func renamedProductNotInstalled() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        for name in ["IdeaIC2020.3", "IntelliJIdea2021.1"] {
            try fixture.makeVersion("JetBrains/\(name)")
            try fixture.age("JetBrains/\(name)")
        }

        let results = try await Self.scan([Self.family(root: root)], installed: [])

        #expect(results.count == 2)
    }

    @Test("tied newest versions across a lineage are kept when any folder was used recently",
          arguments: [["IdeaIC2025.2", "IntelliJIdea2025.2"], ["IntelliJIdea2025.2", "IdeaIC2025.2"]])
    func tiedNewestKept(creationOrder: [String]) async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        for name in creationOrder + ["IdeaIC2024.1"] {
            try fixture.makeVersion("JetBrains/\(name)")
        }
        try fixture.age("JetBrains/IdeaIC2025.2")
        try fixture.age("JetBrains/IdeaIC2024.1")

        let results = try await Self.scan([Self.family(root: root)], installed: [])

        #expect(results.map(\.name) == ["IntelliJ IDEA Community — 2024.1"])
    }

    @Test("PyCharmCE folders follow the unified PyCharm installation")
    func pyCharmLineage() async throws {
        let fixture = try Self.makeFixture()
        let root = try fixture.makeDir("JetBrains")
        for name in ["PyCharmCE2024.3", "PyCharmCE2024.1"] {
            try fixture.makeVersion("JetBrains/\(name)")
            try fixture.age("JetBrains/\(name)")
        }

        let results = try await Self.scan([Self.family(root: root)], installed: ["PyCharm2025.1"])

        #expect(results.map(\.name) == ["PyCharm Community — 2024.1"])
    }

    @Test("installed names are computed at most once across families")
    func installedNamesComputedOnce() async throws {
        let fixture = try Self.makeFixture()
        let jetBrains = try fixture.makeDir("JetBrains")
        let google = try fixture.makeDir("Google")
        try fixture.makeVersion("JetBrains/GoLand2021.1")
        try fixture.makeVersion("Google/AndroidStudio2024.1")
        let calls = CallCounter()
        let adapter = StaleVersionScanAdapter(
            families: [Self.family(root: jetBrains), Self.family(root: google, prefix: "AndroidStudio")],
            installedIDEDataDirectories: { calls.increment(); return [] }
        )

        _ = adapter.discoverGroups()

        #expect(calls.total == 1)
    }

    @Test("default families register the IDE settings roots")
    func defaultFamilies() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)")
        let families = StaleVersionScanAdapter.defaultFamilies(homeDirectory: home)

        let jetBrains = try #require(families.first { $0.id == "jetbrains-ide-settings" })
        #expect(jetBrains.roots == [home.appendingPathComponent("Library/Application Support/JetBrains", isDirectory: true)])
        #expect(jetBrains.style == .versionedProductFolders(productPrefix: nil))

        let android = try #require(families.first { $0.id == "android-studio-settings" })
        #expect(android.roots == [home.appendingPathComponent("Library/Application Support/Google", isDirectory: true)])
        #expect(android.style == .versionedProductFolders(productPrefix: "AndroidStudio"))
    }
}
