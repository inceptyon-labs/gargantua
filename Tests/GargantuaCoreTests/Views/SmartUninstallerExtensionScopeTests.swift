import Foundation
import Testing
@testable import GargantuaCore

@Suite("SmartUninstallerViewModel — extension scope")
@MainActor
struct SmartUninstallerExtensionScopeTests {
    private func makeExtension(id: String, path: String, version: String? = "1.0.0") -> AppInfo {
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
                profileNames: [],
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
}
