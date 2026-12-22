import Foundation
import Testing
@testable import GargantuaCore

@Suite("VendorUninstallerFinder")
struct VendorUninstallerFinderTests {
    private static let team = "TEAMID1234"

    /// Trusts bundles by file name, so each test says which signatures hold.
    private struct StubVerifier: TeamSignatureVerifying {
        var untrusted: Set<String> = []

        func developerName(ofBundle bundleURL: URL, signedBy teamIdentifier: String) -> String? {
            guard teamIdentifier == VendorUninstallerFinderTests.team,
                  !untrusted.contains(bundleURL.lastPathComponent) else { return nil }
            return "Example Inc"
        }
    }

    private final class Folder {
        let url: URL

        init() throws {
            url = FileManager.default.temporaryDirectory
                .resolvingSymlinksInPath()
                .appendingPathComponent("vendor-uninstaller-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }

        deinit { try? FileManager.default.removeItem(at: url) }

        @discardableResult
        func addApp(_ path: String, info: [String: Any] = [:]) throws -> URL {
            let bundle = url.appendingPathComponent(path, isDirectory: true)
            let contents = bundle.appendingPathComponent("Contents", isDirectory: true)
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let plist = info.merging(["CFBundleIdentifier": "com.example.app"]) { current, _ in current }
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
            return bundle
        }

        func app(_ path: String, name: String, signatureValid: Bool? = true) -> AppInfo {
            AppInfo(
                bundleID: "com.example.app", name: name,
                bundlePath: url.appendingPathComponent(path).path,
                teamIdentifier: VendorUninstallerFinderTests.team, signatureValid: signatureValid
            )
        }
    }

    @Test("Finds an uninstaller next to the app")
    func findsNeighbor() throws {
        let folder = try Folder()
        try folder.addApp("DaVinci Resolve.app")
        try folder.addApp("DaVinci Remote Monitor.app")
        let uninstaller = try folder.addApp("Uninstall Resolve.app")

        let found = VendorUninstallerFinder(verifier: StubVerifier())
            .uninstaller(for: folder.app("DaVinci Resolve.app", name: "Resolve"))

        #expect(found == VendorUninstaller(
            bundlePath: uninstaller.path, name: "Uninstall Resolve", developerName: "Example Inc"
        ))
    }

    @Test("Finds an uninstaller inside the app bundle")
    func findsBundled() throws {
        let folder = try Folder()
        try folder.addApp("zoom.us.app")
        try folder.addApp("zoom.us.app/Contents/Frameworks/ZoomUninstaller.app")
        // A file listed just before Frameworks must not make the search skip it.
        for index in 0 ..< 50 {
            try Data().write(to: folder.url.appendingPathComponent("zoom.us.app/Contents/file\(index).dat"))
        }

        let found = VendorUninstallerFinder(verifier: StubVerifier())
            .uninstaller(for: folder.app("zoom.us.app", name: "zoom.us"))

        #expect(found?.name == "ZoomUninstaller")
    }

    @Test("Follows a Finder alias and keeps the alias's name")
    func followsAlias() throws {
        let folder = try Folder()
        try folder.addApp("Premiere/Premiere 2027.app")
        let target = try folder.addApp("Support/PPRO_27.app")
        let bookmark = try target.bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(bookmark, to: folder.url.appendingPathComponent("Premiere/Uninstall Premiere 2027"))

        let found = VendorUninstallerFinder(verifier: StubVerifier())
            .uninstaller(for: folder.app("Premiere/Premiere 2027.app", name: "Premiere"))

        #expect(found?.bundlePath == target.path)
        #expect(found?.name == "Uninstall Premiere 2027")
    }

    @Test("Ignores an alias that opens another version's uninstaller", arguments: [
        ("Support/Uninstall Premiere 2026.app", [:]),
        ("Support/PPRO_26.app", ["CFBundleName": "Uninstall Premiere 2026"]),
    ])
    func ignoresMislabeledAlias(path: String, info: [String: String]) throws {
        let folder = try Folder()
        try folder.addApp("Premiere/Premiere 2027.app")
        let bookmark = try folder.addApp(path, info: info).bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(bookmark, to: folder.url.appendingPathComponent("Premiere/Uninstall Premiere 2027"))

        #expect(VendorUninstallerFinder(verifier: StubVerifier())
            .uninstaller(for: folder.app("Premiere/Premiere 2027.app", name: "Premiere")) == nil)
    }

    @Test("Offers nothing when the app was replaced or removed since the scan")
    func requiresSameApp() throws {
        let folder = try Folder()
        try folder.addApp("Demo.app", info: ["CFBundleIdentifier": "com.example.other"])
        try folder.addApp("Gone Uninstaller.app")
        try folder.addApp("Uninstall Demo.app")
        let finder = VendorUninstallerFinder(verifier: StubVerifier())

        #expect(finder.uninstaller(for: folder.app("Demo.app", name: "Demo")) == nil)
        #expect(finder.uninstaller(for: folder.app("Gone.app", name: "Gone")) == nil)
    }

    @Test("Ignores uninstallers that name another product or no product", arguments: [
        "Uninstaller.app", "Uninstall Premiere 2026.app", "ZoomVDIUninstaller.app",
    ])
    func ignoresOtherNames(fileName: String) throws {
        let folder = try Folder()
        try folder.addApp("Premiere 2027.app")
        try folder.addApp(fileName)

        #expect(VendorUninstallerFinder(verifier: StubVerifier())
            .uninstaller(for: folder.app("Premiere 2027.app", name: "Premiere")) == nil)
    }

    @Test("Offers nothing when two uninstallers match, or one also fits a neighboring app")
    func rejectsAmbiguity() throws {
        let twoMatches = try Folder()
        try twoMatches.addApp("Demo.app")
        try twoMatches.addApp("Uninstall Demo.app")
        try twoMatches.addApp("Demo Uninstaller.app")
        let shared = try Folder()
        try shared.addApp("Suite Writer.app")
        try shared.addApp("Suite Sheets.app")
        try shared.addApp("Uninstall Suite.app")
        let sharedDisplayName = try Folder()
        try sharedDisplayName.addApp("Writer.app")
        try sharedDisplayName.addApp("Sheets.app", info: ["CFBundleDisplayName": "Suite Sheets"])
        try sharedDisplayName.addApp("Uninstall Suite.app")
        let finder = VendorUninstallerFinder(verifier: StubVerifier())

        #expect(finder.uninstaller(for: twoMatches.app("Demo.app", name: "Demo")) == nil)
        #expect(finder.uninstaller(for: shared.app("Suite Writer.app", name: "Suite Writer")) == nil)
        #expect(finder.uninstaller(for: sharedDisplayName.app("Writer.app", name: "Suite Writer")) == nil)
    }

    @Test("Requires a trusted signature on both the uninstaller and the app")
    func requiresSignatures() throws {
        let folder = try Folder()
        try folder.addApp("Demo.app")
        try folder.addApp("Uninstall Demo.app")
        let app = folder.app("Demo.app", name: "Demo")
        let unsignedApp = folder.app("Demo.app", name: "Demo", signatureValid: false)

        #expect(VendorUninstallerFinder(verifier: StubVerifier()).uninstaller(for: app) != nil)
        #expect(VendorUninstallerFinder(verifier: StubVerifier(untrusted: ["Uninstall Demo.app"])).uninstaller(for: app) == nil)
        #expect(VendorUninstallerFinder(verifier: StubVerifier()).uninstaller(for: unsignedApp) == nil)
    }

    @Test("Skips background-only helpers")
    func skipsBackgroundOnly() throws {
        let folder = try Folder()
        try folder.addApp("Demo.app")
        try folder.addApp("Demo.app/Contents/Library/LaunchAgents/Demo Uninstaller.app", info: ["LSBackgroundOnly": true])

        #expect(VendorUninstallerFinder(verifier: StubVerifier())
            .uninstaller(for: folder.app("Demo.app", name: "Demo")) == nil)
    }

    @Test("Only an uninstaller beside its one installed app counts as attached")
    func attachedUninstallers() {
        func app(_ id: String, _ path: String, team: String = Self.team) -> AppInfo {
            AppInfo(
                bundleID: id, name: VendorUninstallerMatcher.fileName(of: path),
                bundlePath: path, teamIdentifier: team, signatureValid: true
            )
        }
        let resolve = app("resolve", "/Applications/DaVinci Resolve/DaVinci Resolve.app")
        let resolveUninstaller = app("resolve.uninstall", "/Applications/DaVinci Resolve/Uninstall Resolve.app")
        let otherTeam = app("fake.uninstall", "/Applications/DaVinci Resolve/DaVinci Uninstaller.app", team: "OTHER12345")
        let orphan = app("vdi.uninstall", "/Applications/ZoomVDIUninstaller.app")

        #expect(VendorUninstallerMatcher.attachedUninstallerIDs(
            in: [resolve, resolveUninstaller, otherTeam, orphan]
        ) == ["resolve.uninstall"])
        #expect(VendorUninstallerMatcher.attachedUninstallerIDs(in: [resolveUninstaller, orphan]).isEmpty)
    }
}
