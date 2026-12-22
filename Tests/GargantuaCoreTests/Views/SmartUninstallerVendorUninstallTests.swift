import Foundation
import GargantuaLicensing
import Testing
@testable import GargantuaCore

private let demoUninstaller = VendorUninstaller(
    bundlePath: "/nonexistent/Uninstall Demo.app", name: "Uninstall Demo", developerName: "Example Inc"
)

/// Hands out its answers in order, repeating the last.
private final class StubFinder: VendorUninstallerFinding, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [VendorUninstaller?]

    init(_ answers: VendorUninstaller?...) { self.answers = answers }

    func uninstaller(for _: AppInfo) -> VendorUninstaller? {
        lock.withLock { answers.count > 1 ? answers.removeFirst() : answers[0] }
    }
}

/// Stands in for the uninstaller: `onOpen` is what it does to the disk.
@MainActor
private final class StubOpener: VendorUninstallerOpening {
    struct Failure: Error {}
    private(set) var opened: [String] = []
    var hasQuit = true
    var onOpen: () throws -> Void = {}

    func open(bundlePath: String) async throws -> @MainActor @Sendable () -> Bool {
        opened.append(bundlePath)
        try onOpen()
        return { self.hasQuit }
    }
}

/// An app and two of its files in a temporary folder.
private final class DemoInstall {
    let folder: URL
    let app: AppInfo
    let bundle: RemnantItem
    let cache: RemnantItem
    let receipt: RemnantItem

    init() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vendor-run-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func file(_ name: String) throws -> String {
            let url = folder.appendingPathComponent(name)
            try Data("x".utf8).write(to: url)
            return url.path
        }
        let app = try makeApp(size: 500, bundlePath: file("Demo.app"))
        bundle = makeRemnant(id: "bundle", app: app, category: .other, path: app.bundlePath, size: 500, safety: .review)
        cache = try makeRemnant(id: "rule-0", app: app, path: file("cache"))
        receipt = try makeRemnant(id: "rule-1", app: app, path: file("receipt-file"), safety: .review)
        self.folder = folder
        self.app = app
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func remove(_ items: RemnantItem...) throws {
        for item in items { try FileManager.default.removeItem(atPath: item.path) }
    }
}

@Suite("SmartUninstallerViewModel — vendor uninstaller")
@MainActor
struct SmartUninstallerVendorUninstallTests {
    /// `rescan` is what the planner finds once the app is gone.
    private func makeViewModel(
        _ demo: DemoInstall, opener: StubOpener, audit: SpyUninstallAuditRecorder,
        finder: StubFinder = StubFinder(demoUninstaller), rescan: [RemnantItem] = []
    ) -> SmartUninstallerViewModel {
        let first = makePlan(app: demo.app, bundle: demo.bundle, remnants: [demo.cache, demo.receipt])
        let second = makePlan(app: demo.app, remnants: rescan)
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [demo.app]),
            planner: StubPlanner(build: { _, includeAppBundle in includeAppBundle ? first : second }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: first))),
            vendorRunner: VendorUninstallRunner(finder: finder, opener: opener, auditRecorder: audit),
            postExecutionLinger: 0
        )
        vm.vendorPollInterval = .milliseconds(5)
        return vm
    }

    private func reviewedPlan(_ vm: SmartUninstallerViewModel) throws -> UninstallPlan {
        guard case .reviewingPlan(let plan) = vm.phase else {
            Issue.record("Expected plan review, got \(vm.phase)")
            throw CancellationError()
        }
        return plan
    }

    /// Allows a minute: in a licensed build the first license check reads the keychain, which can take many seconds.
    private func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(60)
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(condition())
    }

    @Test("When the app is gone, reviews the rescan plus earlier finds still on disk")
    func removed() async throws {
        let demo = try DemoInstall()
        let opener = StubOpener()
        opener.onOpen = { try demo.remove(demo.bundle) }
        let audit = SpyUninstallAuditRecorder()
        // The rescan reuses "rule-1" for the cache, the ID the receipt file had.
        let rescanned = makeRemnant(id: "rule-1", app: demo.app, path: demo.cache.path)
        let vm = makeViewModel(demo, opener: opener, audit: audit, rescan: [rescanned])
        await vm.loadApps()
        await vm.selectApp(demo.app)
        #expect(vm.vendorUninstaller == demoUninstaller)

        await vm.runVendorUninstaller()

        let plan = try reviewedPlan(vm)
        #expect(opener.opened == [demoUninstaller.bundlePath])
        #expect(plan.appBundle == nil)
        #expect(plan.remnants.map(\.path) == [demo.cache.path, demo.receipt.path])
        #expect(Set(plan.remnants.map(\.id)).count == 2)
        #expect(vm.selectedScanResults.map(\.path) == [demo.cache.path])
        #expect(vm.vendorNotice == .removed)
        #expect(vm.vendorUninstaller == nil)
        #expect(vm.apps.isEmpty)

        #expect(audit.entries.map(\.status) == [.attempted, .completed])
        #expect(Set(audit.entries.map(\.id)).count == 1)
        #expect(audit.entries.last?.cleanupMethod == .toolNative)
        #expect(audit.entries.last?.files.map(\.path) == [demo.app.bundlePath])
        #expect(audit.entries.last?.bytesFreed == 500)
    }

    @Test("Quitting without removing the app keeps waiting; stopping returns to the original plan")
    func stillInstalled() async throws {
        let demo = try DemoInstall()
        let opener = StubOpener()
        opener.onOpen = { try demo.remove(demo.cache) }
        let audit = SpyUninstallAuditRecorder()
        let vm = makeViewModel(demo, opener: opener, audit: audit)
        await vm.selectApp(demo.app)

        vm.runTracked { await vm.runVendorUninstaller() }
        await waitUntil { vm.vendorAppStillInstalled }
        guard case .vendorUninstalling = vm.phase else {
            Issue.record("Expected to still be waiting, got \(vm.phase)")
            return
        }

        vm.stopWaitingForVendorUninstaller()
        await waitUntil { vm.vendorNotice == .stillInstalled }

        let plan = try reviewedPlan(vm)
        #expect(plan.allItems.map(\.id) == ["bundle", "rule-1"])
        #expect(vm.selectedIDs.isEmpty)
        #expect(vm.vendorUninstaller == demoUninstaller)
        #expect(audit.entries.map(\.status) == [.attempted, .completed])
        #expect(audit.entries.last?.files.isEmpty == true)
        #expect(audit.entries.last?.commandArguments == [demoUninstaller.bundlePath, demo.app.bundlePath])
        #expect(audit.entries.last?.bytesFreed == 0)
    }

    @Test("An open uninstaller holds the rescan until Check again")
    func checkAgain() async throws {
        let demo = try DemoInstall()
        let opener = StubOpener()
        opener.hasQuit = false
        let audit = SpyUninstallAuditRecorder()
        let vm = makeViewModel(demo, opener: opener, audit: audit)
        await vm.selectApp(demo.app)
        vm.runTracked { await vm.runVendorUninstaller() }
        await waitUntil { vm.isVendorUninstallerOpen }

        vm.checkVendorUninstaller()
        #expect(vm.vendorAppStillInstalled)

        try demo.remove(demo.bundle)
        try await Task.sleep(for: .milliseconds(50))
        #expect(vm.isVendorUninstallerOpen)

        vm.checkVendorUninstaller()
        await waitUntil { vm.vendorNotice == .removed }
        #expect(audit.entries.count == 2)
    }

    @Test("After the window closes, waits only until the uninstaller quits")
    func windowClosed() async throws {
        let demo = try DemoInstall()
        let opener = StubOpener()
        opener.hasQuit = false
        let audit = SpyUninstallAuditRecorder()
        let vm = makeViewModel(demo, opener: opener, audit: audit)
        await vm.selectApp(demo.app)
        vm.runTracked { await vm.runVendorUninstaller() }
        await waitUntil { vm.isVendorUninstallerOpen }

        vm.isWindowOpen = false
        try await Task.sleep(for: .milliseconds(50))
        #expect(vm.isVendorUninstallerOpen)

        opener.hasQuit = true
        await waitUntil { vm.vendorNotice == .stillInstalled }
        #expect(audit.entries.map(\.status) == [.attempted, .completed])
    }

    @Test("Carries over current sizes, leaving out emptied folders but not links to removed files")
    func carriesOverCurrentState() throws {
        let demo = try DemoInstall()
        let folder = demo.folder.appendingPathComponent("emptied")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let link = demo.folder.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: demo.folder.appendingPathComponent("gone"))
        let emptied = makeRemnant(id: "rule-2", app: demo.app, path: folder.path, size: 5_000_000)
        let dangling = makeRemnant(id: "rule-3", app: demo.app, path: link.path)
        // The root helper refuses links, so offering this one could only fail.
        let helperLink = demo.folder.appendingPathComponent("helper-link")
        try FileManager.default.createSymbolicLink(at: helperLink, withDestinationURL: demo.folder.appendingPathComponent("gone"))
        let helper = makeRemnant(id: "rule-4", app: demo.app, category: .helpers, path: helperLink.path)

        let plan = makePlan(app: demo.app).carryingOver([demo.cache, emptied, dangling, helper])

        #expect(plan.remnants.map(\.path) == [demo.cache.path, link.path])
        #expect(plan.remnants.first?.size == 1)
    }

    @Test("Doesn't open the uninstaller of an app that is already gone")
    func appAlreadyGone() async throws {
        let demo = try DemoInstall()
        let opener = StubOpener()
        let audit = SpyUninstallAuditRecorder()
        let vm = makeViewModel(demo, opener: opener, audit: audit)
        await vm.selectApp(demo.app)
        try demo.remove(demo.bundle)

        await vm.runVendorUninstaller()

        #expect(isPhase(vm.phase, "failed"))
        #expect(opener.opened.isEmpty)
        #expect(audit.entries.isEmpty)
    }

    @Test("A protected app's uninstaller is neither offered nor opened")
    func protectedApp() async throws {
        let demo = try DemoInstall()
        let opener = StubOpener()
        let audit = SpyUninstallAuditRecorder()
        let policy = ProtectedRootPolicy(entries: [ProtectedRootEntry(path: demo.app.bundlePath, reason: "Keep", source: .user)])
        let runner = VendorUninstallRunner(
            finder: StubFinder(demoUninstaller), opener: opener, auditRecorder: audit, protectedRoots: { policy }
        )

        #expect(runner.uninstaller(for: demo.app) == nil)
        await #expect(throws: VendorUninstallError.appProtected(demo.app.name, reason: "Keep")) {
            _ = try await runner.start(
                demoUninstaller, plan: makePlan(app: demo.app), authorization: .unchecked(.uninstaller)
            )
        }
        #expect(opener.opened.isEmpty)
        #expect(audit.entries.isEmpty)
    }

    @Test("Opens the verified uninstaller, not a running one with the same bundle ID")
    func noSubstitution() {
        #expect(!WorkspaceVendorUninstallerOpener.configuration.allowsRunningApplicationSubstitution)
    }

    @Test("Doesn't open an uninstaller that changed since it was found")
    func changedUninstaller() async throws {
        let demo = try DemoInstall()
        let opener = StubOpener()
        let audit = SpyUninstallAuditRecorder()
        let vm = makeViewModel(demo, opener: opener, audit: audit, finder: StubFinder(demoUninstaller, nil))
        await vm.selectApp(demo.app)

        await vm.runVendorUninstaller()

        #expect(isPhase(vm.phase, "failed"))
        #expect(opener.opened.isEmpty)
        #expect(audit.entries.isEmpty)
    }

    @Test("An uninstaller that won't open fails with its attempt closed out")
    func openFailure() async throws {
        let demo = try DemoInstall()
        let opener = StubOpener()
        opener.onOpen = { throw StubOpener.Failure() }
        let audit = SpyUninstallAuditRecorder()
        let vm = makeViewModel(demo, opener: opener, audit: audit)
        await vm.selectApp(demo.app)

        await vm.runVendorUninstaller()

        #expect(isPhase(vm.phase, "failed"))
        #expect(audit.entries.map(\.status) == [.attempted, .completed])
    }

    @Test("Refuses a license token for another surface")
    func wrongSurface() async throws {
        let demo = try DemoInstall()
        let opener = StubOpener()
        let runner = VendorUninstallRunner(
            finder: StubFinder(demoUninstaller), opener: opener, auditRecorder: SpyUninstallAuditRecorder()
        )
        await #expect(throws: UninstallExecutionError.licenseBlocked(.noLicense)) {
            _ = try await runner.start(
                demoUninstaller, plan: makePlan(app: demo.app), authorization: .unchecked(.deepClean)
            )
        }
        #expect(opener.opened.isEmpty)
    }
}
