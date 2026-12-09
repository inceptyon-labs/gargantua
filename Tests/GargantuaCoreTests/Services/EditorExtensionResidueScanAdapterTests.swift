import Foundation
import Testing
@testable import GargantuaCore

@Suite("EditorExtensionResidueScanAdapter")
struct EditorExtensionResidueScanAdapterTests {

    private struct StubProcesses: ProcessSnapshotProviding {
        let samples: [RawProcessSample]
        func snapshot() -> [RawProcessSample] { samples }
    }

    private static func sample(_ path: String, start: UInt64) -> RawProcessSample {
        RawProcessSample(
            pid: 1, parentPID: 0, uid: 0, command: "x", executablePath: path,
            startTimeUnixSeconds: start, cpuTimeNanoseconds: 0, residentBytes: 0, sampledAt: Date()
        )
    }

    private static let past = Date(timeIntervalSince1970: 0)

    private static let editorExe = "/Applications/Test Editor.app/Contents/MacOS/Electron"

    private struct Fixture {
        let root: URL
        var extensions: URL { root.appendingPathComponent("ext", isDirectory: true) }
        var editor: EditorDefinition {
            EditorDefinition(
                id: "test", displayName: "Test Editor", extensionsDirectory: extensions,
                userDataDirectory: root.appendingPathComponent("data", isDirectory: true),
                appBundleNames: ["Test Editor.app"]
            )
        }

        init() throws {
            let tmp = FileManager.default.temporaryDirectory.path
            // Scan paths come back with /var resolved to /private/var, as process paths do.
            let real = realpath(tmp, nil).map { String(cString: $0) } ?? tmp
            root = URL(fileURLWithPath: real, isDirectory: true)
                .appendingPathComponent("EditorExtensionResidueScanAdapterTests-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root.appendingPathComponent("ext"), withIntermediateDirectories: true)
        }

        func registry(_ json: String = "[]", modified: Date? = nil) throws {
            let url = extensions.appendingPathComponent("extensions.json")
            try json.write(to: url, atomically: true, encoding: .utf8)
            if let modified {
                try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
            }
        }

        func obsolete(_ names: [String]) throws {
            let map = names.map { "\"\($0)\":true" }.joined(separator: ",")
            try "{\(map)}".write(to: extensions.appendingPathComponent(".obsolete"), atomically: true, encoding: .utf8)
        }

        func setCreated(_ date: Date, _ dir: URL) throws {
            try FileManager.default.setAttributes([.creationDate: date], ofItemAtPath: dir.path)
        }

        func profileRegistry(_ json: String = "[]") throws {
            let dir = root.appendingPathComponent("data/User/profiles/p1", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try json.write(to: dir.appendingPathComponent("extensions.json"), atomically: true, encoding: .utf8)
        }

        @discardableResult
        func folder(
            _ name: String, id: String = "pub.ext", version: String = "1.0.0", display: String = "Ext",
            created: Date = EditorExtensionResidueScanAdapterTests.past
        ) throws -> URL {
            let dir = extensions.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let parts = id.split(separator: ".").map(String.init)
            try """
            {"publisher":"\(parts[0])","name":"\(parts[1])","version":"\(version)","displayName":"\(display)"}
            """.write(to: dir.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
            try "payload".write(to: dir.appendingPathComponent("data.txt"), atomically: true, encoding: .utf8)
            try setCreated(created, dir)
            return dir
        }

        func entry(_ id: String, _ version: String, _ folder: String, stamp: Int64? = nil) -> String {
            let meta = stamp.map { ",\"metadata\":{\"installedTimestamp\":\($0)}" } ?? ""
            return "{\"identifier\":{\"id\":\"\(id)\"},\"version\":\"\(version)\",\"relativeLocation\":\"\(folder)\"\(meta)}"
        }

        func scan(
            _ samples: [RawProcessSample] = [], pinned: Set<String> = [], categories: Set<String>? = nil,
            editorOverride: EditorDefinition? = nil, now: Date = Date()
        ) async throws -> [ScanResult] {
            try await EditorExtensionResidueScanAdapter(
                editors: [editorOverride ?? editor], processes: StubProcesses(samples: samples),
                pinnedPaths: pinned, categories: categories, now: { now }
            ).scan(progress: nil)
        }
    }

    @Test("obsolete folder is safe at 92")
    func obsoleteFolder() async throws {
        let f = try Fixture()
        try f.registry()
        try f.folder("pub.ext-1.0.0")
        try f.obsolete(["pub.ext-1.0.0"])
        let results = try await f.scan()
        #expect(results.count == 1)
        #expect(results[0].safety == .safe)
        #expect(results[0].confidence == 92)
    }

    @Test("superseded folder is review at 85 and names the registered version")
    func supersededFolder() async throws {
        let f = try Fixture()
        try f.registry("[\(f.entry("pub.ext", "2.0.0", "pub.ext-2.0.0", stamp: 1000))]")
        try f.folder("pub.ext-1.0.0")
        try f.folder("pub.ext-2.0.0", version: "2.0.0")
        let results = try await f.scan()
        #expect(results.count == 1)
        #expect(results[0].safety == .review)
        #expect(results[0].confidence == 85)
        #expect(results[0].explanation.contains("2.0.0"))
    }

    @Test("uninstalled folder is review at 75")
    func uninstalledFolder() async throws {
        let f = try Fixture()
        try f.registry()
        try f.folder("pub.ext-1.0.0")
        let results = try await f.scan()
        #expect(results.count == 1)
        #expect(results[0].safety == .review)
        #expect(results[0].confidence == 75)
    }

    @Test("registered folder is not emitted")
    func registeredFolder() async throws {
        let f = try Fixture()
        try f.registry("[\(f.entry("pub.ext", "1.0.0", "pub.ext-1.0.0", stamp: 1000))]")
        try f.folder("pub.ext-1.0.0")
        #expect(try await f.scan().isEmpty)
    }

    @Test("running editor holds back a successor installed after it started, not one installed before")
    func runningEditorSuccessor() async throws {
        let f = try Fixture()
        try f.registry("[\(f.entry("pub.ext", "2.0.0", "pub.ext-2.0.0", stamp: 2_000_000))]")
        try f.folder("pub.ext-1.0.0")
        try f.folder("pub.ext-2.0.0", version: "2.0.0")
        #expect(try await f.scan([Self.sample(Self.editorExe, start: 1000)]).isEmpty)
        #expect(try await f.scan([Self.sample(Self.editorExe, start: 5000)]).count == 1)
    }

    @Test("running editor with no successor holds back when the registry changed after start")
    func runningEditorRegistryChanged() async throws {
        let f = try Fixture()
        try f.registry(modified: Date(timeIntervalSince1970: 2000))
        try f.folder("pub.ext-1.0.0")
        #expect(try await f.scan([Self.sample(Self.editorExe, start: 1000)]).isEmpty)
        #expect(try await f.scan([Self.sample(Self.editorExe, start: 3000)]).count == 1)
    }

    @Test("a process running from inside the folder holds it back")
    func processInsideFolder() async throws {
        let f = try Fixture()
        try f.registry()
        let dir = try f.folder("pub.ext-1.0.0")
        let running = Self.sample(dir.path + "/bin/server", start: 1)
        #expect(try await f.scan([running]).isEmpty)
    }

    @Test("pinned path is not emitted")
    func pinnedPath() async throws {
        let f = try Fixture()
        try f.registry()
        let dir = try f.folder("pub.ext-1.0.0")
        #expect(try await f.scan(pinned: [dir.path]).isEmpty)
    }

    @Test("other categories return nothing")
    func otherCategory() async throws {
        let f = try Fixture()
        try f.registry()
        try f.folder("pub.ext-1.0.0")
        #expect(try await f.scan(categories: ["browsers"]).isEmpty)
    }

    @Test("result id, name, tags and source format")
    func resultFormat() async throws {
        let f = try Fixture()
        try f.registry()
        let dir = try f.folder("Pub.Ext-1.0.0", display: "My Ext")
        let result = try #require(try await f.scan().first)
        #expect(result.id == "editor-extension-residue:test:pub-ext-1-0-0")
        #expect(result.name == "Test Editor — My Ext 1.0.0")
        #expect(result.path == dir.path)
        #expect(result.tags == ["developer", "editor-extension", "stale_versions", "test"].sorted())
        #expect(result.source.name == "Test Editor")
        #expect(result.category == "dev_artifacts")
        #expect(!result.regenerates)
    }

    @Test("unparseable registry yields no results")
    func badRegistry() async throws {
        let f = try Fixture()
        try f.registry("not json")
        try f.folder("pub.ext-1.0.0")
        #expect(try await f.scan().isEmpty)
    }

    @Test("running editor with a nil-stamp registration holds the folder back")
    func nilStampHeld() async throws {
        let f = try Fixture()
        try f.registry("[\(f.entry("pub.ext", "2.0.0", "pub.ext-2.0.0"))]")
        try f.folder("pub.ext-1.0.0")
        #expect(try await f.scan([Self.sample(Self.editorExe, start: 1000)]).isEmpty)
    }

    @Test("a successor stamp or registry mtime exactly at editor start holds the folder back")
    func startBoundary() async throws {
        let f = try Fixture()
        try f.registry("[\(f.entry("pub.ext", "2.0.0", "pub.ext-2.0.0", stamp: 1_000_000))]")
        try f.folder("pub.ext-1.0.0")
        #expect(try await f.scan([Self.sample(Self.editorExe, start: 1000)]).isEmpty)

        let g = try Fixture()
        try g.registry(modified: Date(timeIntervalSince1970: 1000))
        try g.folder("pub.ext-1.0.0")
        #expect(try await g.scan([Self.sample(Self.editorExe, start: 1000)]).isEmpty)
    }

    @Test("an empty folder is not emitted")
    func emptyFolder() async throws {
        let f = try Fixture()
        try f.registry()
        let dir = f.extensions.appendingPathComponent("pub.ext-1.0.0", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try f.setCreated(Self.past, dir)
        #expect(try await f.scan().isEmpty)
    }

    @Test("a helper process inside the app bundle does not count as the editor running")
    func helperNotEditor() async throws {
        let f = try Fixture()
        try f.registry("[\(f.entry("pub.ext", "2.0.0", "pub.ext-2.0.0", stamp: 2_000_000))]")
        try f.folder("pub.ext-1.0.0")
        let helper = "/Applications/Test Editor.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"
        #expect(try await f.scan([Self.sample(helper, start: 1000)]).count == 1)
    }

    @Test("a folder registered only in a profile registry is not emitted")
    func profileOnlyRegistration() async throws {
        let f = try Fixture()
        try f.registry()
        try f.profileRegistry("[\(f.entry("pub.ext", "1.0.0", "pub.ext-1.0.0", stamp: 1000))]")
        try f.folder("pub.ext-1.0.0")
        #expect(try await f.scan().isEmpty)
    }

    @Test("folder matching ignores case")
    func caseInsensitive() async throws {
        let f = try Fixture()
        try f.registry("[\(f.entry("Foo.Bar", "1.0.0", "Foo.Bar-1.0.0", stamp: 1000))]")
        try f.folder("foo.bar-1.0.0", id: "foo.bar")
        #expect(try await f.scan().isEmpty)
    }

    @Test("a recently created folder is held back; an older one is emitted")
    func recentCreation() async throws {
        let f = try Fixture()
        try f.registry()
        let now = Date()
        try f.folder("pub.ext-1.0.0", created: now.addingTimeInterval(-60))
        #expect(try await f.scan(now: now).isEmpty)
        try f.setCreated(now.addingTimeInterval(-3600), f.extensions.appendingPathComponent("pub.ext-1.0.0"))
        #expect(try await f.scan(now: now).count == 1)
    }

    @Test("with several registries a running editor holds back when any registry changed after start")
    func multiRegistryHeld() async throws {
        let f = try Fixture()
        try f.registry("[\(f.entry("pub.ext", "2.0.0", "pub.ext-2.0.0", stamp: 1000))]",
                       modified: Date(timeIntervalSince1970: 100))
        try f.profileRegistry()
        try f.folder("pub.ext-1.0.0")
        try f.folder("pub.ext-2.0.0", version: "2.0.0")
        #expect(try await f.scan([Self.sample(Self.editorExe, start: 2000)]).isEmpty)
    }

    @Test("a process under the symlink-resolved folder path holds it back")
    func symlinkedExtensionsDir() async throws {
        let f = try Fixture()
        try f.registry()
        let dir = try f.folder("pub.ext-1.0.0")
        let link = f.root.deletingLastPathComponent().appendingPathComponent("link-\(UUID().uuidString)")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: f.root.path)
        defer { try? FileManager.default.removeItem(at: link) }
        let viaLink = EditorDefinition(
            id: "test", displayName: "Test Editor",
            extensionsDirectory: link.appendingPathComponent("ext", isDirectory: true),
            userDataDirectory: f.root.appendingPathComponent("data", isDirectory: true),
            appBundleNames: ["Test Editor.app"]
        )
        #expect(try await f.scan(editorOverride: viaLink).count == 1)
        let running = Self.sample(dir.path + "/bin/server", start: 1)
        #expect(try await f.scan([running], editorOverride: viaLink).isEmpty)
    }
}
