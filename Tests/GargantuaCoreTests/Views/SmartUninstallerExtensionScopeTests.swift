import Foundation
import Testing
@testable import GargantuaCore

private struct StubCatalog: EditorExtensionCataloging {
    var installed: [AppInfo] = []
    var leftovers: [AppInfo] = []
    var refresh: @Sendable (AppInfo) -> AppInfo? = { $0 }
    func installedExtensions() -> [AppInfo] { installed }
    func remnantsOnlyCandidates() -> [AppInfo] { leftovers }
    func refreshed(_ app: AppInfo) -> AppInfo? { refresh(app) }
}

@Suite("SmartUninstallerViewModel — extension scope")
@MainActor
struct SmartUninstallerExtensionScopeTests {
    private func makeExtension(id: String, path: String, version: String? = "1.0.0", profiles: [String] = []) -> AppInfo {
        let publisher = String(id.split(separator: ".").first ?? "")
        return AppInfo(
            bundleID: "editor-extension:vscode:\(id)",
            name: id,
            bundlePath: path,
            editorExtension: EditorExtensionReference(
                editorID: "vscode",
                editorName: "VS Code",
                extensionID: id,
                publisher: publisher,
                version: version,
                userDataDirectory: "/tmp/Code",
                extensionsDirectory: "/tmp/.vscode/extensions",
                editorAppPath: nil,
                cliName: nil,
                profileNames: profiles,
                sharedWithOtherInstalls: false,
                otherRegisteredExtensionIDs: []
            )
        )
    }

    private func makeViewModel(apps: [AppInfo], extensions: [AppInfo]) -> SmartUninstallerViewModel {
        let app = makeApp()
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: apps),
            planner: StubPlanner(build: { app, _ in makePlan(app: app) }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: makePlan(app: app))))
        )
        vm.apps = apps
        vm.extensionItems = extensions
        return vm
    }

    @Test("visibleApps follows scope and matches extension fields")
    func visibleByScopeAndQuery() {
        let ext = makeExtension(id: "ms-python.python", path: "/private")
        let vm = makeViewModel(apps: [makeApp(bundleID: "a", name: "Alpha")], extensions: [ext])

        #expect(vm.visibleApps.map(\.bundleID) == ["a"])
        vm.scope = .extensions
        #expect(vm.visibleApps.map(\.bundleID) == [ext.bundleID])

        for query in ["ms-python", "VS code"] {
            vm.query = query
            #expect(vm.visibleApps.count == 1)
        }
        vm.query = "alpha"
        #expect(vm.visibleApps.isEmpty)
    }

    @Test("remnants-only items survive pruneMissingApps")
    func remnantsOnlySurvivePrune() {
        let leftovers = makeExtension(id: "acme.gone", path: "", version: nil)
        let missing = makeExtension(id: "acme.stale", path: "/Applications/__GargantuaTestMissing__")
        let vm = makeViewModel(apps: [], extensions: [leftovers, missing])
        #expect(leftovers.isRemnantsOnly)

        vm.pruneMissingApps()

        #expect(vm.extensionItems.map(\.bundleID) == [leftovers.bundleID])
    }

    @Test("changing scope clears the batch selection")
    func scopeChangeClearsSelection() {
        let vm = makeViewModel(apps: [makeApp(bundleID: "a", name: "Alpha")], extensions: [])
        vm.toggleMultiSelect(bundleID: "a")
        #expect(!vm.multiSelected.isEmpty)

        vm.scope = .extensions

        #expect(vm.multiSelected.isEmpty)
    }

    @Test("a successfully executed remnants-only item leaves the extension list")
    func executedRemnantsOnlyRemoved() {
        let leftovers = makeExtension(id: "acme.gone", path: "", version: nil)
        let installed = makeExtension(id: "acme.live", path: "/tmp/acme.live-1.0.0")
        let vm = makeViewModel(apps: [], extensions: [leftovers, installed])
        let plan = makePlan(app: leftovers, remnants: [makeRemnant(id: "r1", app: leftovers)])

        vm.removeExecutedRemnantsOnly(leftovers, result: makeExecutionResult(plan: plan, succeeded: false))
        #expect(vm.extensionItems.count == 2)

        vm.removeExecutedRemnantsOnly(installed, result: makeExecutionResult(plan: plan))
        #expect(vm.extensionItems.count == 2)

        vm.removeExecutedRemnantsOnly(leftovers, result: makeExecutionResult(plan: plan))
        #expect(vm.extensionItems.map(\.bundleID) == [installed.bundleID])
    }

    private func makeCatalogViewModel(
        catalog: StubCatalog,
        apps: [AppInfo] = [],
        planner: @escaping @Sendable (AppInfo, Bool) -> UninstallPlan = { app, _ in makePlan(app: app) }
    ) -> (SmartUninstallerViewModel, StubExecutor) {
        let executor = StubExecutor(result: .success(makeExecutionResult(plan: makePlan(app: makeApp()))))
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: apps),
            planner: StubPlanner(build: planner),
            executor: executor,
            extensionCatalog: catalog
        )
        return (vm, executor)
    }

    @Test("loadExtensionItems keeps installed items and drops leftovers whose plan is empty")
    func loadDropsEmptyLeftovers() async {
        let installed = makeExtension(id: "acme.live", path: "/tmp/acme.live-1.0.0")
        let withData = makeExtension(id: "acme.data", path: "", version: nil)
        let empty = makeExtension(id: "acme.empty", path: "", version: nil)
        let (vm, _) = makeCatalogViewModel(
            catalog: StubCatalog(installed: [installed], leftovers: [withData, empty]),
            planner: { app, _ in
                makePlan(app: app, remnants: app.bundleID == withData.bundleID ? [makeRemnant(id: "r", app: app)] : [])
            }
        )
        let items = await vm.loadExtensionItems()
        #expect(items.map(\.bundleID) == [installed.bundleID, withData.bundleID])
    }

    @Test("loadApps publishes apps before extensions finish loading")
    func appsDoNotWaitForExtensions() async throws {
        let ext = makeExtension(id: "acme.live", path: "/tmp/acme.live-1.0.0")
        let (vm, _) = makeCatalogViewModel(catalog: StubCatalog(installed: [ext]), apps: [makeApp(bundleID: "a", name: "Alpha")])
        await vm.loadApps()
        #expect(vm.apps.map(\.bundleID) == ["a"])
        #expect(isPhase(vm.phase, "pickingApp"))
        #expect(vm.extensionsLoading)
        await vm.extensionLoadTask?.value
        #expect(!vm.extensionsLoading)
        #expect(vm.extensionItems.map(\.bundleID) == [ext.bundleID])
    }

    @Test("selectApp plans against the refreshed extension and drops a vanished one")
    func selectAppRefreshes() async {
        let ext = makeExtension(id: "acme.live", path: "/tmp/acme.live-1.0.0")
        var catalog = StubCatalog(installed: [ext])
        catalog.refresh = { _ in nil }
        let (vm, _) = makeCatalogViewModel(catalog: catalog)
        vm.extensionItems = [ext]
        vm.multiSelected = [ext.bundleID]

        await vm.selectApp(ext)

        #expect(isPhase(vm.phase, "pickingApp"))
        #expect(vm.extensionItems.isEmpty)
        #expect(vm.multiSelected.isEmpty)
    }

    @Test("selectApp plans the refreshed extension and writes it back to the picker")
    func selectAppPlansRefreshed() async {
        let ext = makeExtension(id: "acme.live", path: "/tmp/acme.live-1.0.0")
        let updated = makeExtension(id: "acme.live", path: "/tmp/acme.live-1.0.0", profiles: ["Work"])
        var catalog = StubCatalog(installed: [ext])
        catalog.refresh = { _ in updated }
        let (vm, _) = makeCatalogViewModel(catalog: catalog)
        vm.extensionItems = [ext]

        await vm.selectApp(ext)

        #expect(vm.currentPlan?.app.editorExtension?.profileNames == ["Work"])
        #expect(vm.extensionItems.first?.editorExtension?.profileNames == ["Work"])
    }

    @Test("batch planning plans the refreshed extension")
    func batchPlansRefreshed() async {
        let ext = makeExtension(id: "acme.live", path: "/tmp/acme.live-1.0.0")
        let updated = makeExtension(id: "acme.live", path: "/tmp/acme.live-1.0.0", profiles: ["Work"])
        var catalog = StubCatalog(installed: [ext])
        catalog.refresh = { _ in updated }
        let (vm, _) = makeCatalogViewModel(catalog: catalog)
        vm.extensionItems = [ext]
        vm.multiSelected = [ext.bundleID]

        await vm.startBatchUninstall()

        #expect(vm.batchPlans.first?.app.editorExtension?.profileNames == ["Work"])
        #expect(vm.extensionItems.first?.editorExtension?.profileNames == ["Work"])
    }

    @Test("batch planning skips extensions that vanished and plans refreshed ones")
    func batchRefreshes() async {
        let gone = makeExtension(id: "acme.gone", path: "/tmp/acme.gone-1.0.0")
        let live = makeExtension(id: "acme.live", path: "/tmp/acme.live-1.0.0")
        var catalog = StubCatalog(installed: [gone, live])
        catalog.refresh = { $0.bundleID == gone.bundleID ? nil : $0 }
        let (vm, _) = makeCatalogViewModel(catalog: catalog)
        vm.extensionItems = [gone, live]
        vm.multiSelected = [gone.bundleID, live.bundleID]

        await vm.startBatchUninstall()

        #expect(vm.batchPlans.map(\.app.bundleID) == [live.bundleID])
        #expect(vm.extensionItems.map(\.bundleID) == [live.bundleID])
    }

    @Test("batch execution removes executed remnants-only rows")
    func batchRemovesRemnantsOnly() async {
        let leftovers = makeExtension(id: "acme.gone", path: "", version: nil)
        let plan = makePlan(app: leftovers, remnants: [makeRemnant(id: "r1", app: leftovers)])
        let (vm, executor) = makeCatalogViewModel(catalog: StubCatalog(leftovers: [leftovers]))
        executor.result = .success(makeExecutionResult(plan: plan))
        vm.extensionItems = [leftovers]
        vm.batchPlans = [plan]
        vm.selectedIDs = ["r1"]

        await vm.executeBatch()

        #expect(vm.extensionItems.isEmpty)
    }

    @Test("extension-specific empty-state copy has no system-app hint")
    func scopeAwareHiddenSystemMatches() {
        let system = makeApp(bundleID: "sys", name: "Alpha", isSystemApp: true)
        let (vm, _) = makeCatalogViewModel(catalog: StubCatalog(), apps: [system])
        vm.apps = [system]
        vm.query = "alpha"
        #expect(vm.hiddenSystemMatchCount == 1)
        vm.scope = .extensions
        #expect(vm.hiddenSystemMatchCount == 0)
    }

    @Test("batch summary notes are distinct")
    func distinctNotes() {
        let plan = makePlan(app: makeApp())
        func result(_ note: String?) -> UninstallExecutionResult {
            UninstallExecutionResult(
                cleanupResult: makeExecutionResult(plan: plan).cleanupResult, dryRun: false,
                privilegedItems: [], auditWritten: true, editorReloadNote: note
            )
        }
        let notes = SmartUninstallerView.distinctEditorNotes([result("a"), result("a"), result("b"), result(nil)])
        #expect(notes == ["a", "b"])
    }
}
