import Foundation
import Testing
@testable import GargantuaCore

@Suite("JetBrainsInstallationIndex")
struct JetBrainsInstallationIndexTests {

    private static func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("JetBrainsInstallationIndexTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @discardableResult
    private static func makeBundle(_ root: URL, _ relative: String, productInfo: String?) throws -> URL {
        let bundle = root.appendingPathComponent(relative, isDirectory: true)
        let resources = bundle.appendingPathComponent("Contents/Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        if let productInfo {
            try Data(productInfo.utf8).write(to: resources.appendingPathComponent("product-info.json"))
        }
        return bundle
    }

    @Test("reads dataDirectoryName from bundles")
    func readsDataDirectoryName() throws {
        let root = try Self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let a = try Self.makeBundle(root, "A.app", productInfo: #"{"name":"x","dataDirectoryName":"AndroidStudio2026.2.2"}"#)
        let b = try Self.makeBundle(root, "B.app", productInfo: #"{"dataDirectoryName":"IdeaIC2022.3"}"#)

        #expect(JetBrainsInstallationIndex.installedDataDirectoryNames(bundles: [a, b]) == ["AndroidStudio2026.2.2", "IdeaIC2022.3"])
    }

    @Test("skips bundles without a readable dataDirectoryName")
    func skipsUnreadable() throws {
        let root = try Self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let none = try Self.makeBundle(root, "None.app", productInfo: nil)
        let bad = try Self.makeBundle(root, "Bad.app", productInfo: "{not json")
        let missing = try Self.makeBundle(root, "Missing.app", productInfo: #"{"name":"x"}"#)
        let empty = try Self.makeBundle(root, "Empty.app", productInfo: #"{"dataDirectoryName":""}"#)

        #expect(JetBrainsInstallationIndex.installedDataDirectoryNames(bundles: [none, bad, missing, empty]).isEmpty)
    }

    @Test("toolboxBundles finds apps in the legacy tree and tolerates a missing root")
    func toolboxBundles() throws {
        let root = try Self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let app = try Self.makeBundle(root, "IDEA-U/ch-0/241.1/IntelliJ IDEA.app", productInfo: nil)

        let found = JetBrainsInstallationIndex.toolboxBundles(appsRoot: root)
        #expect(found.map(\.lastPathComponent) == [app.lastPathComponent])
        #expect(JetBrainsInstallationIndex.toolboxBundles(appsRoot: root.appendingPathComponent("nope")).isEmpty)
    }
}
