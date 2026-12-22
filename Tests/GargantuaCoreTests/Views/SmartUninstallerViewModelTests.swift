import Foundation
import Testing
@testable import GargantuaCore

// MARK: - App picker tests

@Suite("SmartUninstallerViewModel — app picker")
@MainActor
struct SmartUninstallerAppPickerTests {
    @Test("loadApps() populates the picker and advances phase")
    func loadAppsAdvances() async {
        let apps = [makeApp(bundleID: "a", name: "Alpha"), makeApp(bundleID: "b", name: "Beta")]
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: apps),
            planner: StubPlanner(build: { app, _ in makePlan(app: app) }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: makePlan(app: apps[0]))))
        )

        await vm.loadApps()

        #expect(vm.apps.count == 2)
        #expect(isPhase(vm.phase, "pickingApp"))
    }

    @Test("query filter matches name, displayName, and bundleID")
    func queryFilter() async {
        let alpha = AppInfo(
            bundleID: "com.acme.alpha",
            name: "Alpha",
            displayName: "Alpha Pro",
            bundlePath: "/Applications/Alpha.app"
        )
        let beta = AppInfo(bundleID: "com.example.beta", name: "Beta", bundlePath: "/Applications/Beta.app")
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [alpha, beta]),
            planner: StubPlanner(build: { app, _ in makePlan(app: app) }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: makePlan(app: alpha))))
        )
        await vm.loadApps()

        vm.query = "pro"
        #expect(vm.visibleApps.map(\.bundleID) == ["com.acme.alpha"])

        vm.query = "example"
        #expect(vm.visibleApps.map(\.bundleID) == ["com.example.beta"])
    }

    @Test("A vendor uninstaller is listed only once its app is gone")
    func hidesAttachedUninstaller() async {
        func app(_ id: String, _ path: String) -> AppInfo {
            AppInfo(bundleID: id, name: id, bundlePath: path, teamIdentifier: "TEAMID1234", signatureValid: true)
        }
        let demo = app("demo", "/nonexistent/Demo.app")
        let uninstaller = app("demo.uninstall", "/nonexistent/Uninstall Demo.app")
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [demo, uninstaller]),
            planner: StubPlanner(build: { app, _ in makePlan(app: app) }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: makePlan(app: demo))))
        )

        // Checked for a batch before the app it belongs to was found.
        vm.toggleMultiSelect(bundleID: "demo.uninstall")
        await vm.loadApps()
        #expect(vm.visibleApps.map(\.bundleID) == ["demo"])
        #expect(vm.listedApps.count == 1)
        #expect(vm.multiSelected.isEmpty)

        vm.pruneUninstalledApps([demo])
        #expect(vm.visibleApps.map(\.bundleID) == ["demo.uninstall"])
    }

    @Test("system app filter hides system apps unless toggled")
    func systemAppFilter() async {
        let user = makeApp(bundleID: "user", name: "User", isSystemApp: false)
        let system = makeApp(bundleID: "system", name: "System", isSystemApp: true)
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [user, system]),
            planner: StubPlanner(build: { app, _ in makePlan(app: app) }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: makePlan(app: user))))
        )
        await vm.loadApps()

        #expect(vm.visibleApps.map(\.bundleID) == ["user"])
        vm.showSystemApps = true
        #expect(Set(vm.visibleApps.map(\.bundleID)) == ["user", "system"])
    }

    @Test("sort=size orders largest first")
    func sortBySize() async {
        let small = makeApp(bundleID: "small", name: "Small", size: 1_000)
        let big = makeApp(bundleID: "big", name: "Big", size: 1_000_000_000)
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [small, big]),
            planner: StubPlanner(build: { app, _ in makePlan(app: app) }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: makePlan(app: small))))
        )
        await vm.loadApps()

        vm.applySort(.size)
        #expect(vm.visibleApps.map(\.bundleID) == ["big", "small"])
    }

    @Test("applySort flips direction when re-tapping the active field")
    func applySortFlipsDirection() async {
        let small = makeApp(bundleID: "small", name: "Small", size: 1_000)
        let big = makeApp(bundleID: "big", name: "Big", size: 1_000_000_000)
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [small, big]),
            planner: StubPlanner(build: { app, _ in makePlan(app: app) }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: makePlan(app: small))))
        )
        await vm.loadApps()

        // Default: name ascending → Big before Small alphabetically.
        #expect(vm.sort == .name)
        #expect(vm.sortAscending == true)
        #expect(vm.visibleApps.map(\.bundleID) == ["big", "small"])

        // Tapping Name again flips to descending.
        vm.applySort(.name)
        #expect(vm.sortAscending == false)
        #expect(vm.visibleApps.map(\.bundleID) == ["small", "big"])

        // Switching to Size resets to its default (descending).
        vm.applySort(.size)
        #expect(vm.sortAscending == false)
        #expect(vm.visibleApps.map(\.bundleID) == ["big", "small"])

        // Tapping Size again flips to ascending (smallest first).
        vm.applySort(.size)
        #expect(vm.sortAscending == true)
        #expect(vm.visibleApps.map(\.bundleID) == ["small", "big"])
    }

    @Test("pruneMissingApps drops apps whose bundle path no longer exists on disk")
    func pruneMissingDropsStaleEntries() async {
        // /private exists on every Mac and isn't going anywhere; the synthetic
        // /Applications/__GargantuaTestMissing__.app reliably does not.
        let real = makeApp(bundleID: "real", name: "Real", bundlePath: "/private")
        let stale = makeApp(
            bundleID: "stale",
            name: "Stale",
            bundlePath: "/Applications/__GargantuaTestMissing__.app"
        )
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [real, stale]),
            planner: StubPlanner(build: { app, _ in makePlan(app: app) }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: makePlan(app: real))))
        )
        await vm.loadApps()
        #expect(vm.apps.count == 2)

        vm.toggleMultiSelect(bundleID: "stale")
        vm.pruneMissingApps()

        #expect(vm.apps.map(\.bundleID) == ["real"])
        #expect(vm.multiSelected.contains("stale") == false)
    }

    @Test("lastUsed direction flips between most-recent and oldest first")
    func sortByLastUsedFlips() async {
        let now = Date()
        let recent = makeApp(bundleID: "recent", name: "Recent", lastUsed: now)
        let old = makeApp(bundleID: "old", name: "Old", lastUsed: now.addingTimeInterval(-86_400 * 30))
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [recent, old]),
            planner: StubPlanner(build: { app, _ in makePlan(app: app) }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: makePlan(app: recent))))
        )
        await vm.loadApps()

        vm.applySort(.lastUsed)
        #expect(vm.sortAscending == false)
        #expect(vm.visibleApps.map(\.bundleID) == ["recent", "old"])

        vm.applySort(.lastUsed)
        #expect(vm.sortAscending == true)
        #expect(vm.visibleApps.map(\.bundleID) == ["old", "recent"])
    }
}

// MARK: - Plan review tests

@Suite("SmartUninstallerViewModel — plan review")
@MainActor
struct SmartUninstallerPlanReviewTests {
    @Test("selectApp() pre-selects safe items, leaves review/protected unselected")
    func selectAppPreselection() async {
        let app = makeApp()
        let safe = makeRemnant(id: "safe1", app: app, safety: .safe)
        let review = makeRemnant(id: "rev1", app: app, safety: .review)
        let prot = makeRemnant(id: "prot1", app: app, safety: .protected_)
        let plan = makePlan(app: app, remnants: [safe, review, prot])

        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [app]),
            planner: StubPlanner(build: { _, _ in plan }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: plan)))
        )

        await vm.selectApp(app)

        #expect(vm.selectedIDs == ["safe1"])
        #expect(isPhase(vm.phase, "reviewingPlan"))
        #expect(vm.includeProtected == false)
    }

    @Test("toggleSelection ignores protected items until unlocked")
    func protectedGating() async {
        let app = makeApp()
        let prot = makeRemnant(id: "prot1", app: app, safety: .protected_)
        let plan = makePlan(app: app, remnants: [prot])
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [app]),
            planner: StubPlanner(build: { _, _ in plan }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: plan)))
        )
        await vm.selectApp(app)

        vm.toggleSelection(prot)
        #expect(vm.selectedIDs.contains("prot1") == false)

        vm.setIncludeProtected(true)
        vm.toggleSelection(prot)
        #expect(vm.selectedIDs.contains("prot1"))
    }

    @Test("setIncludeProtected(false) deselects any protected items already in the set")
    func deselectProtectedOnLock() async {
        let app = makeApp()
        let prot = makeRemnant(id: "prot1", app: app, safety: .protected_)
        let safe = makeRemnant(id: "safe1", app: app, safety: .safe)
        let plan = makePlan(app: app, remnants: [safe, prot])
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [app]),
            planner: StubPlanner(build: { _, _ in plan }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: plan)))
        )
        await vm.selectApp(app)
        vm.setIncludeProtected(true)
        vm.toggleSelection(prot)
        #expect(vm.selectedIDs == ["safe1", "prot1"])

        vm.setIncludeProtected(false)
        #expect(vm.selectedIDs == ["safe1"])
    }

    @Test("canProceed is false when protected items selected without unlock")
    func canProceedBlockedByProtected() async {
        let app = makeApp()
        let prot = makeRemnant(id: "prot1", app: app, safety: .protected_)
        let plan = makePlan(app: app, remnants: [prot])
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [app]),
            planner: StubPlanner(build: { _, _ in plan }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: plan)))
        )
        await vm.selectApp(app)
        vm.setIncludeProtected(true)
        vm.toggleSelection(prot)
        #expect(vm.canProceed)

        vm.setIncludeProtected(false)
        #expect(vm.canProceed == false)
    }

    @Test("selectAll / deselectAll respect protected lock")
    func bulkSelectionRespectsLock() async {
        let app = makeApp()
        let a = makeRemnant(id: "a", app: app, safety: .safe)
        let b = makeRemnant(id: "b", app: app, safety: .review)
        let c = makeRemnant(id: "c", app: app, safety: .protected_)
        let plan = makePlan(app: app, remnants: [a, b, c])
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [app]),
            planner: StubPlanner(build: { _, _ in plan }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: plan)))
        )
        await vm.selectApp(app)
        vm.deselectAll(in: [a, b, c])
        #expect(vm.selectedIDs.isEmpty)

        vm.selectAll(in: [a, b, c])
        #expect(vm.selectedIDs == ["a", "b"])

        vm.setIncludeProtected(true)
        vm.selectAll(in: [a, b, c])
        #expect(vm.selectedIDs == ["a", "b", "c"])
    }

    @Test("selectedTotalBytes sums only selected items")
    func selectedTotal() async {
        let app = makeApp()
        let a = makeRemnant(id: "a", app: app, size: 1_000_000)
        let b = makeRemnant(id: "b", app: app, size: 5_000_000, safety: .review)
        let plan = makePlan(app: app, remnants: [a, b])
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [app]),
            planner: StubPlanner(build: { _, _ in plan }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: plan)))
        )
        await vm.selectApp(app)
        #expect(vm.selectedTotalBytes == 1_000_000)
        vm.toggleSelection(b)
        #expect(vm.selectedTotalBytes == 6_000_000)
    }
}

@Suite("SmartUninstallerViewModel — quick uninstall")
@MainActor
struct SmartUninstallerQuickUninstallTests {
    @Test("Severing a Quick Uninstall while it plans leaves no confirmation pending")
    func severedQuickUninstallLeavesNoConfirmation() async {
        let app = makeApp(bundleID: "a", name: "Alpha")
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: [app]),
            planner: StubPlanner(build: { app, _ in makePlan(app: app) }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: makePlan(app: app))))
        )
        await vm.loadApps()

        await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await vm.quickUninstall(app)
        }.value

        #expect(!vm.quickConfirmActive)
    }
}

@Suite("SmartUninstallerViewModel — leftover counts")
@MainActor
struct SmartUninstallerCategoryCountTests {
    @Test("Every app's leftover-category count arrives after loading")
    func countsArrive() async throws {
        let apps = [makeApp(bundleID: "a", name: "Alpha"), makeApp(bundleID: "b", name: "Beta")]
        let vm = SmartUninstallerViewModel(
            appScanner: StubAppScanner(apps: apps),
            planner: StubPlanner(build: { app, _ in makePlan(app: app) }),
            executor: StubExecutor(result: .success(makeExecutionResult(plan: makePlan(app: apps[0]))))
        )

        await vm.loadApps()
        for _ in 0 ..< 100 where vm.categoryCounts.count < apps.count {
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(Set(vm.categoryCounts.keys) == ["a", "b"])
    }
}
