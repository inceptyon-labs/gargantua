import Foundation
import Testing
@testable import GargantuaCore

@Suite("EditorExtensionCatalog")
struct EditorExtensionCatalogTests {

    private struct Fixture {
        let root: URL

        init() {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("EditorExtensionCatalogTests-\(UUID().uuidString)", isDirectory: true)
        }

        func editor(_ id: String, extensions: String? = nil, cli: String = "") -> EditorDefinition {
            EditorDefinition(
                id: id, displayName: id.uppercased(),
                extensionsDirectory: root.appendingPathComponent(extensions ?? "\(id)/ext", isDirectory: true),
                userDataDirectory: root.appendingPathComponent("\(id)/data", isDirectory: true),
                appBundleNames: ["\(id).app"], cliName: cli
            )
        }

        func write(_ text: String, to url: URL) throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }

        /// Registers `Pub.Name` version `version` and creates its folder with a package.json.
        func install(_ editor: EditorDefinition, id: String, version: String = "1.0.0") throws {
            let lower = id.lowercased()
            let folder = "\(lower)-\(version)"
            let parts = lower.split(separator: ".", maxSplits: 1).map(String.init)
            try write("{\"publisher\":\"\(parts[0])\",\"name\":\"\(parts[1])\",\"version\":\"\(version)\",\"displayName\":\"Disp \(parts[1])\"}",
                      to: editor.extensionsDirectory.appendingPathComponent("\(folder)/package.json"))
            try write("payload", to: editor.extensionsDirectory.appendingPathComponent("\(folder)/main.js"))
            let registry = editor.extensionsDirectory.appendingPathComponent("extensions.json")
            var entries = ((try? Data(contentsOf: registry)).flatMap {
                try? JSONSerialization.jsonObject(with: $0)
            } as? [[String: Any]]) ?? []
            entries.append(["identifier": ["id": id], "version": version, "relativeLocation": folder])
            try JSONSerialization.data(withJSONObject: entries).write(to: registry)
        }

        func emptyRegistry(_ editor: EditorDefinition) throws {
            try write("[]", to: editor.extensionsDirectory.appendingPathComponent("extensions.json"))
        }
    }

    @Test("lists installed extensions with synthetic id, size and reference")
    func installed() throws {
        let f = Fixture()
        let code = f.editor("code", cli: "code")
        try f.install(code, id: "Pub.Name", version: "2.0.0")
        let apps = EditorExtensionCatalog(editors: [code], appLocator: { _ in URL(fileURLWithPath: "/Apps/Code.app") })
            .installedExtensions()
        let app = try #require(apps.first)
        #expect(apps.count == 1)
        #expect(app.bundleID == "editor-extension:code:pub.name")
        #expect(app.name == "Disp name")
        #expect(app.shortVersion == "2.0.0")
        #expect(app.bundlePath.hasSuffix("pub.name-2.0.0"))
        #expect((app.sizeOnDisk ?? 0) > 0)
        #expect(app.isEditorExtension)
        let ref = try #require(app.editorExtension)
        #expect(ref.publisher == "pub")
        #expect(ref.cliName == "code")
        #expect(ref.editorAppPath == "/Apps/Code.app")
        #expect(ref.userDataDirectory == code.userDataDirectory.path)
        #expect(!ref.sharedWithOtherInstalls)
    }

    @Test("profile names come from storage.json and profile registries")
    func profiles() throws {
        let f = Fixture()
        let code = f.editor("code")
        try f.install(code, id: "Pub.Name")
        try f.write("""
        {"userDataProfiles":[{"location":"p1","name":"Work"},{"location":"p2","name":"Play"}]}
        """, to: code.userDataDirectory.appendingPathComponent("User/globalStorage/storage.json"))
        try f.write("[{\"identifier\":{\"id\":\"PUB.name\"},\"relativeLocation\":\"pub.name-1.0.0\"}]",
                    to: code.userDataDirectory.appendingPathComponent("User/profiles/p1/extensions.json"))
        try f.write("[{\"identifier\":{\"id\":\"other.ext\"},\"relativeLocation\":\"other.ext-1.0.0\"}]",
                    to: code.userDataDirectory.appendingPathComponent("User/profiles/p2/extensions.json"))
        let app = try #require(EditorExtensionCatalog(editors: [code], appLocator: { _ in nil }).installedExtensions().first)
        #expect(app.editorExtension?.profileNames == ["Work"])
    }

    @Test("an id registered in two groups is shared; sibling ids are listed")
    func shared() throws {
        let f = Fixture()
        let a = f.editor("a")
        let b = f.editor("b")
        try f.install(a, id: "pub.shared")
        try f.install(a, id: "pub.only-a")
        try f.install(b, id: "pub.shared")
        try f.install(b, id: "pub.only-b")
        let apps = EditorExtensionCatalog(editors: [a, b], appLocator: { _ in nil }).installedExtensions()
        let sharedApp = try #require(apps.first { $0.bundleID == "editor-extension:a:pub.shared" })
        #expect(sharedApp.editorExtension?.sharedWithOtherInstalls == true)
        #expect(sharedApp.editorExtension?.otherRegisteredExtensionIDs == ["pub.only-a", "pub.only-b"])
        let onlyA = try #require(apps.first { $0.bundleID == "editor-extension:a:pub.only-a" })
        #expect(onlyA.editorExtension?.sharedWithOtherInstalls == false)
    }

    @Test("editors sharing one extensions dir form one group")
    func groupedEditors() throws {
        let f = Fixture()
        let a = f.editor("a", extensions: "shared/ext")
        let b = f.editor("b", extensions: "shared/ext")
        try f.install(a, id: "pub.name")
        let apps = EditorExtensionCatalog(editors: [a, b], appLocator: { _ in nil }).installedExtensions()
        #expect(apps.count == 1)
        #expect(apps.first?.editorExtension?.sharedWithOtherInstalls == false)
    }

    @Test("a group whose snapshot is nil is skipped")
    func nilSnapshotSkipped() throws {
        let f = Fixture()
        let a = f.editor("a")
        let b = f.editor("b")
        try f.install(a, id: "pub.name")
        try f.write("not json", to: b.extensionsDirectory.appendingPathComponent("extensions.json"))
        let apps = EditorExtensionCatalog(editors: [a, b], appLocator: { _ in nil }).installedExtensions()
        #expect(apps.map(\.bundleID) == ["editor-extension:a:pub.name"])
    }

    private func fixtureApp(_ f: Fixture, builtIn: [String] = []) throws -> URL {
        let app = f.root.appendingPathComponent("Fixture.app", isDirectory: true)
        for id in builtIn {
            let parts = id.split(separator: ".").map(String.init)
            try f.write("{\"publisher\":\"\(parts[0])\",\"name\":\"\(parts[1])\"}",
                        to: app.appendingPathComponent("Contents/Resources/app/extensions/\(parts[1])/package.json"))
        }
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        return app
    }

    @Test("remnants-only come from globalStorage and cached VSIXs, excluding registered and built-in ids")
    func remnantsOnly() throws {
        let f = Fixture()
        let code = f.editor("code")
        try f.install(code, id: "pub.registered")
        let storage = code.userDataDirectory.appendingPathComponent("User/globalStorage", isDirectory: true)
        for name in ["Pub.Gone", "pub.registered", "nodot", ".hidden.x", "GitHub.Copilot-Chat"] {
            try FileManager.default.createDirectory(at: storage.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try f.write("db", to: storage.appendingPathComponent("state.vscdb"))
        let app = try fixtureApp(f, builtIn: ["github.copilot-chat"])
        let apps = EditorExtensionCatalog(editors: [code], appLocator: { _ in app }).remnantsOnlyCandidates()
        #expect(apps.map(\.bundleID) == ["editor-extension:code:pub.gone"])
        #expect(apps.allSatisfy { $0.bundlePath.isEmpty && $0.editorExtension?.version == nil })
        #expect(apps.first?.name == "pub.gone")
    }

    @Test("a group whose editor app can't be located yields no remnants-only candidates")
    func remnantsOnlyNeedsApp() throws {
        let f = Fixture()
        let code = f.editor("code")
        try f.emptyRegistry(code)
        try FileManager.default.createDirectory(
            at: code.userDataDirectory.appendingPathComponent("User/globalStorage/pub.gone"), withIntermediateDirectories: true)
        #expect(EditorExtensionCatalog(editors: [code], appLocator: { _ in nil }).remnantsOnlyCandidates().isEmpty)
    }

    @Test("a cached VSIX alone is evidence for a remnants-only candidate")
    func remnantsOnlyVSIXCache() throws {
        let f = Fixture()
        let code = f.editor("code")
        try f.emptyRegistry(code)
        let cache = code.userDataDirectory.appendingPathComponent("CachedExtensionVSIXs", isDirectory: true)
        try f.write("x", to: cache.appendingPathComponent("Pub.Cached-1.2.3"))
        try f.write("x", to: cache.appendingPathComponent("pub.other-extra-3.0.1"))
        let app = try fixtureApp(f)
        let apps = EditorExtensionCatalog(editors: [code], appLocator: { _ in app }).remnantsOnlyCandidates()
        #expect(apps.map(\.bundleID) == ["editor-extension:code:pub.cached", "editor-extension:code:pub.other-extra"])
    }

    @Test("appLocator is injected per editor")
    func locator() throws {
        let f = Fixture()
        let code = f.editor("code")
        try f.install(code, id: "pub.name")
        let app = try #require(EditorExtensionCatalog(editors: [code], appLocator: { editor in
            URL(fileURLWithPath: "/X/\(editor.id).app")
        }).installedExtensions().first)
        #expect(app.editorExtension?.editorAppPath == "/X/code.app")
    }

    @Test("a corrupt registry makes inventory incomplete and suppresses remnants-only")
    func corruptRegistry() throws {
        let f = Fixture()
        let code = f.editor("code")
        let other = f.editor("other")
        try f.install(code, id: "pub.name")
        try f.write("not json", to: other.extensionsDirectory.appendingPathComponent("extensions.json"))
        let cache = code.userDataDirectory.appendingPathComponent("CachedExtensionVSIXs", isDirectory: true)
        try f.write("x", to: cache.appendingPathComponent("pub.cached-1.2.3"))
        let app = try fixtureApp(f)
        let catalog = EditorExtensionCatalog(editors: [code, other], appLocator: { _ in app })
        #expect(catalog.remnantsOnlyCandidates().isEmpty)
        let installed = catalog.installedExtensions()
        #expect(installed.count == 1)
        #expect(installed.first?.editorExtension?.inventoryComplete == false)
    }

    @Test("invalid ids are skipped and cliName follows the located editor")
    func invalidAndCLI() throws {
        let f = Fixture()
        let shared = "shared/ext"
        let a = f.editor("a", extensions: shared, cli: "a-cli")
        let b = f.editor("b", extensions: shared, cli: "b-cli")
        try f.install(a, id: "pub.name")
        try f.install(a, id: "bad..id")
        let located = EditorExtensionCatalog(editors: [a, b], appLocator: { $0.id == "b" ? URL(fileURLWithPath: "/X/b.app") : nil })
            .installedExtensions()
        #expect(located.count == 1)
        #expect(located.first?.editorExtension?.cliName == "b-cli")
        #expect(located.first?.editorExtension?.inDefaultProfile == true)
    }

    @Test("a VSIX name only ends the id at a dash followed by a version")
    func vsixVersionParsing() throws {
        let f = Fixture()
        let code = f.editor("code")
        try f.emptyRegistry(code)
        let cache = code.userDataDirectory.appendingPathComponent("CachedExtensionVSIXs", isDirectory: true)
        try f.write("x", to: cache.appendingPathComponent("pub.bar-2fa-1.0.0"))
        let app = try fixtureApp(f)
        let apps = EditorExtensionCatalog(editors: [code], appLocator: { _ in app }).remnantsOnlyCandidates()
        #expect(apps.map(\.bundleID) == ["editor-extension:code:pub.bar-2fa"])
    }

    @Test("grouped editors expose other userData dirs; profiles and default registry follow the located editor")
    func groupedEditorData() throws {
        let f = Fixture()
        let a = f.editor("a", extensions: "shared/ext", cli: "a-cli")
        let b = f.editor("b", extensions: "shared/ext", cli: "b-cli")
        try f.install(a, id: "pub.name")
        for (editor, profile) in [(a, "ProfA"), (b, "ProfB")] {
            let user = editor.userDataDirectory.appendingPathComponent("User", isDirectory: true)
            try f.write("{\"userDataProfiles\":[{\"location\":\"p1\",\"name\":\"\(profile)\"}]}",
                        to: user.appendingPathComponent("globalStorage/storage.json"))
            try f.write("[{\"identifier\":{\"id\":\"pub.name\"},\"version\":\"1.0.0\",\"relativeLocation\":\"pub.name-1.0.0\"}]", to: user.appendingPathComponent("profiles/p1/extensions.json"))
        }
        let catalog = EditorExtensionCatalog(editors: [a, b], appLocator: { URL(fileURLWithPath: "/X/\($0.id).app") })
        let reference = try #require(catalog.installedExtensions().first?.editorExtension)
        #expect(reference.userDataDirectory == a.userDataDirectory.path)
        #expect(reference.additionalUserDataDirectories == [b.userDataDirectory.path])
        #expect(reference.profileNames == ["ProfA"])
        #expect(reference.memberAppPaths == ["/X/a.app", "/X/b.app"])

        let onlyB = EditorExtensionCatalog(editors: [a, b], appLocator: { $0.id == "b" ? URL(fileURLWithPath: "/X/b.app") : nil })
        let bRef = try #require(onlyB.installedExtensions().first?.editorExtension)
        #expect(bRef.profileNames == ["ProfB"])
        #expect(bRef.cliName == "b-cli")
    }

    @Test("refreshed rebuilds installed items without sizing, drops uninstalled ones")
    func refreshedInstalled() throws {
        let f = Fixture()
        let code = f.editor("code")
        try f.install(code, id: "pub.name")
        let catalog = EditorExtensionCatalog(editors: [code], appLocator: { _ in nil })
        let original = try #require(catalog.installedExtensions().first)
        let stale = AppInfo(
            bundleID: original.bundleID, name: original.name, bundlePath: original.bundlePath,
            sizeOnDisk: 12345, editorExtension: original.editorExtension
        )
        #expect(catalog.refreshed(stale)?.sizeOnDisk == 12345)
        try f.emptyRegistry(code)
        #expect(catalog.refreshed(stale) == nil)
    }

    @Test("refreshed handles remnants-only items: still leftover, became installed, or gone")
    func refreshedRemnantsOnly() throws {
        let f = Fixture()
        let code = f.editor("code")
        try f.emptyRegistry(code)
        let storage = code.userDataDirectory.appendingPathComponent("User/globalStorage/pub.gone", isDirectory: true)
        try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)
        let app = try fixtureApp(f)
        let catalog = EditorExtensionCatalog(editors: [code], appLocator: { _ in app })
        let leftover = try #require(catalog.remnantsOnlyCandidates().first)

        let same = try #require(catalog.refreshed(leftover))
        #expect(same.isRemnantsOnly && same.bundleID == leftover.bundleID)

        try f.install(code, id: "pub.gone")
        #expect(catalog.refreshed(leftover) == nil)

        try f.emptyRegistry(code)
        try FileManager.default.removeItem(at: storage)
        #expect(catalog.refreshed(leftover) == nil)
    }

    @Test("refreshed never switches editors when the id is only registered in another one")
    func refreshedDoesNotSwitchEditors() throws {
        let f = Fixture()
        let code = f.editor("code")
        let cursor = f.editor("cursor")
        try f.install(code, id: "pub.name")
        try f.install(cursor, id: "pub.name")
        let catalog = EditorExtensionCatalog(editors: [code, cursor], appLocator: { _ in nil })
        let codeRow = try #require(catalog.installedExtensions().first { $0.editorExtension?.editorID == "code" })
        #expect(catalog.refreshed(codeRow)?.bundleID == codeRow.bundleID)
        try f.emptyRegistry(code)
        #expect(catalog.refreshed(codeRow) == nil)
    }
}
