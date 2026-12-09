import Foundation
import Testing
@testable import GargantuaCore

@Suite("EditorExtensionInventory")
struct EditorExtensionInventoryTests {

    private struct Fixture {
        let root: URL
        var extensions: URL { root.appendingPathComponent("ext", isDirectory: true) }
        var userData: URL { root.appendingPathComponent("data", isDirectory: true) }
        var editor: EditorDefinition {
            EditorDefinition(id: "t", displayName: "T", extensionsDirectory: extensions,
                             userDataDirectory: userData, appBundleNames: [])
        }

        func write(_ text: String, to url: URL) throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        func registry(_ json: String) throws { try write(json, to: extensions.appendingPathComponent("extensions.json")) }
        func profile(_ id: String, _ json: String) throws {
            try write(json, to: userData.appendingPathComponent("User/profiles/\(id)/extensions.json"))
        }
        func folder(_ name: String, package: String? = nil, nls: String? = nil) throws {
            let dir = extensions.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let package { try write(package, to: dir.appendingPathComponent("package.json")) }
            if let nls { try write(nls, to: dir.appendingPathComponent("package.nls.json")) }
        }
    }

    private static func makeFixture(extensionsDir: Bool = true) throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("EditorExtensionInventoryTests-\(UUID().uuidString)", isDirectory: true)
        let fixture = Fixture(root: root)
        if extensionsDir { try FileManager.default.createDirectory(at: fixture.extensions, withIntermediateDirectories: true) }
        return fixture
    }

    @Test("defaults lists the seven editors in order under the given home")
    func defaultsList() {
        let home = URL(fileURLWithPath: "/Users/x", isDirectory: true)
        let editors = EditorDefinition.defaults(homeDirectory: home)
        #expect(editors.map(\.id) == ["vscode", "vscode-insiders", "vscodium", "cursor", "windsurf", "antigravity", "antigravity-ide"])
        #expect(editors[0].extensionsDirectory.path == "/Users/x/.vscode/extensions")
        #expect(editors[0].userDataDirectory.path == "/Users/x/Library/Application Support/Code")
        #expect(editors[5].appBundleNames == ["Antigravity.app"])
        #expect(editors[6].extensionsDirectory.path == "/Users/x/.antigravity-ide/extensions")
        #expect(editors[6].appBundleNames == ["Antigravity IDE.app"])
    }

    @Test("default and profile registries are unioned; IDs lowercased; newest timestamp wins version")
    func registryUnion() throws {
        let f = try Self.makeFixture()
        try f.registry("""
        [{"identifier":{"id":"Foo.Bar"},"version":"1.0.0","relativeLocation":"foo.bar-1.0.0","metadata":{"installedTimestamp":100}}]
        """)
        try f.profile("p1", """
        [{"identifier":{"id":"foo.bar"},"version":"2.0.0","relativeLocation":"foo.bar-2.0.0","metadata":{"installedTimestamp":200}}]
        """)
        try f.profile("empty-profile-has-no-registry-file", "[]")
        try FileManager.default.createDirectory(at: f.userData.appendingPathComponent("User/profiles/none"), withIntermediateDirectories: true)
        let snap = try #require(EditorExtensionInventory().snapshot(for: f.editor))
        #expect(snap.registeredFolderNames == ["foo.bar-1.0.0", "foo.bar-2.0.0"])
        #expect(snap.registeredIDs["foo.bar"] == .some(200))
        #expect(snap.registeredVersions == ["foo.bar": "2.0.0"])
        #expect(snap.registryModifiedAt != nil)
        #expect(snap.registryCount == 3)
    }

    @Test("location.path is used when relativeLocation is absent")
    func locationPathFallback() throws {
        let f = try Self.makeFixture()
        try f.registry("""
        [{"identifier":{"id":"a.b"},"location":{"path":"/Users/x/.vscode/extensions/a.b-1.0.0","scheme":"file"}}]
        """)
        let snap = try #require(EditorExtensionInventory().snapshot(for: f.editor))
        #expect(snap.registeredFolderNames == ["a.b-1.0.0"])
        #expect(snap.registeredIDs.keys.contains("a.b"))
        #expect((snap.registeredIDs["a.b"] ?? 1) == nil)
    }

    @Test("missing default registry, malformed profile registry, or missing extensions dir fails closed")
    func failsClosed() throws {
        let noRegistry = try Self.makeFixture()
        #expect(EditorExtensionInventory().snapshot(for: noRegistry.editor) == nil)

        let badProfile = try Self.makeFixture()
        try badProfile.registry("[]")
        try badProfile.profile("p", "{not json")
        #expect(EditorExtensionInventory().snapshot(for: badProfile.editor) == nil)

        let noDir = try Self.makeFixture(extensionsDir: false)
        #expect(EditorExtensionInventory().snapshot(for: noDir.editor) == nil)
    }

    @Test(".obsolete keeps true keys only; missing file yields empty set")
    func obsolete() throws {
        let f = try Self.makeFixture()
        try f.registry("[]")
        var snap = try #require(EditorExtensionInventory().snapshot(for: f.editor))
        #expect(snap.obsoleteFolderNames.isEmpty)
        try f.write(#"{"a.b-1.0.0":true,"c.d-2.0.0":false}"#, to: f.extensions.appendingPathComponent(".obsolete"))
        snap = try #require(EditorExtensionInventory().snapshot(for: f.editor))
        #expect(snap.obsoleteFolderNames == ["a.b-1.0.0"])
    }

    @Test("dot-entries and plain files are not folders")
    func skipsNonFolders() throws {
        let f = try Self.makeFixture()
        try f.registry("[]")
        try f.folder(".init-default-profile-extensions")
        try f.folder("a.b-1.0.0")
        try f.write("x", to: f.extensions.appendingPathComponent("stray.txt"))
        let snap = try #require(EditorExtensionInventory().snapshot(for: f.editor))
        #expect(snap.folders.map(\.folderName) == ["a.b-1.0.0"])
    }

    @Test("%displayName% resolves via package.nls.json")
    func nlsDisplayName() throws {
        let f = try Self.makeFixture()
        try f.registry("[]")
        try f.folder("Foo.Bar-1.0.0",
                     package: #"{"publisher":"Foo","name":"bar","version":"1.0.0","displayName":"%ext.name%"}"#,
                     nls: #"{"ext.name":"Bar Tools"}"#)
        let folder = try #require(EditorExtensionInventory().snapshot(for: f.editor)?.folders.first)
        #expect(folder.displayName == "Bar Tools")
        #expect(folder.extensionID == "foo.bar")
        #expect(folder.version == "1.0.0")
    }

    @Test("folder name supplies ID and version when package.json is absent")
    func folderNameFallback() throws {
        let f = try Self.makeFixture()
        try f.registry("[]")
        try f.folder("foo.bar-1.2.3-darwin-arm64")
        let folder = try #require(EditorExtensionInventory().snapshot(for: f.editor)?.folders.first)
        #expect(folder.extensionID == "foo.bar")
        #expect(folder.version == "1.2.3")
        #expect(folder.displayName == "foo.bar-1.2.3-darwin-arm64")
    }

    @Test("an entry with neither relativeLocation nor location fails the whole editor closed")
    func entryWithoutLocation() throws {
        let f = try Self.makeFixture()
        try f.registry(#"[{"identifier":{"id":"a.b"},"version":"1.0.0"}]"#)
        #expect(EditorExtensionInventory().snapshot(for: f.editor) == nil)
    }

    @Test("an unreadable profiles directory fails closed")
    func unreadableProfiles() throws {
        let f = try Self.makeFixture()
        try f.registry("[]")
        try f.profile("p1", "[]")
        let dir = f.userData.appendingPathComponent("User/profiles")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }
        #expect(EditorExtensionInventory().snapshot(for: f.editor) == nil)
    }

    @Test("an ID with a stamped and an unstamped entry has a nil stamp but keeps the newest version")
    func mixedStamps() throws {
        let f = try Self.makeFixture()
        try f.registry("""
        [{"identifier":{"id":"a.b"},"version":"1.0.0","relativeLocation":"a.b-1.0.0"},
         {"identifier":{"id":"a.b"},"version":"2.0.0","relativeLocation":"a.b-2.0.0","metadata":{"installedTimestamp":500}}]
        """)
        let snap = try #require(EditorExtensionInventory().snapshot(for: f.editor))
        #expect(snap.registeredIDs.keys.contains("a.b"))
        #expect((snap.registeredIDs["a.b"] ?? 1) == nil)
        #expect(snap.registeredVersions["a.b"] == "2.0.0")
    }

    @Test("a profiles path that is a plain file means no profiles; a symlinked extensions dir is listed")
    func profilesNotADirectoryAndSymlink() throws {
        let f = try Self.makeFixture()
        try f.registry("[]")
        try f.write("x", to: f.userData.appendingPathComponent("User/profiles"))
        try f.folder("pub.ext-1.0.0")
        #expect(try #require(EditorExtensionInventory().snapshot(for: f.editor)).folders.count == 1)

        let link = f.root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: f.extensions.path)
        let viaLink = EditorDefinition(id: "t", displayName: "T", extensionsDirectory: link,
                                       userDataDirectory: f.userData, appBundleNames: [])
        #expect(try #require(EditorExtensionInventory().snapshot(for: viaLink)).folders.map(\.folderName) == ["pub.ext-1.0.0"])
    }
}
