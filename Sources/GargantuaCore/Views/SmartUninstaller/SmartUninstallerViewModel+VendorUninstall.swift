import Foundation

/// What the plan review says after the vendor's uninstaller ran.
public enum VendorUninstallNotice: Sendable, Equatable {
    case removed
    case stillInstalled
}

extension SmartUninstallerViewModel {

    // MARK: - Run

    /// Open the app's own uninstaller and wait. The wait ends when the app is
    /// gone and the uninstaller has quit, or when the user ends it or closes the window.
    public func runVendorUninstaller() async {
        guard case .reviewingPlan(let plan) = phase, let runner = vendorRunner, let uninstaller = vendorUninstaller else {
            return
        }
        vendorNotice = nil
        vendorAppStillInstalled = false
        phase = .vendorUninstalling(plan, uninstaller)

        do {
            let authorization = try await uninstallAuthorization()
            let session = try await runner.start(uninstaller, plan: plan, authorization: authorization)
            vendorSession = session
            while vendorSession?.id == session.id, !Task.isCancelled {
                if session.hasQuit() {
                    if runner.appIsGone(session) || !isWindowOpen {
                        await finishVendorUninstall()
                        return
                    }
                    vendorAppStillInstalled = true
                }
                try? await Task.sleep(for: vendorPollInterval)
            }
        } catch {
            phase = .failed(message: error.localizedDescription)
        }
    }

    // MARK: - While waiting

    /// False until the uninstaller has opened.
    public var isVendorUninstallerOpen: Bool { vendorSession != nil }

    /// The user says the uninstaller is done, even if its window is still open.
    public func checkVendorUninstaller() {
        guard let runner = vendorRunner, let session = vendorSession else { return }
        if runner.appIsGone(session) {
            runTracked { await self.finishVendorUninstall() }
        } else {
            vendorAppStillInstalled = true
        }
    }

    /// Leaves the uninstaller running.
    public func stopWaitingForVendorUninstaller() {
        guard vendorSession != nil else { return }
        runTracked { await self.finishVendorUninstall() }
    }

    // MARK: - Finish

    private func finishVendorUninstall() async {
        guard let runner = vendorRunner, let session = vendorSession else { return }
        vendorSession = nil

        guard runner.finish(session) else {
            // It may have removed part of the app before stopping.
            let plan = session.plan.droppingMissingItems()
            selectedIDs.formIntersection(plan.allItems.map(\.id))
            vendorNotice = .stillInstalled
            phase = .reviewingPlan(plan)
            return
        }

        vendorUninstaller = nil
        selectedIDs = []
        includeProtected = false
        // Every row, not just this app: the uninstaller often removes companion apps and itself.
        pruneMissingApps()

        let app = session.plan.app
        pathStream.clear()
        phase = .scanning(app)
        let planner = observing(self.planner)
        let earlier = session.plan.remnants
        let plan = await Task.detached {
            planner.plan(for: app, includeAppBundle: false).carryingOver(earlier)
        }.value
        guard !Task.isCancelled else { return }
        selectedIDs = Set(plan.allItems.filter { $0.safety.isSelectedByDefault }.map(\.id))
        vendorNotice = .removed
        phase = .reviewingPlan(plan)
    }

    func clearVendorUninstall() {
        vendorUninstaller = nil
        vendorNotice = nil
        vendorAppStillInstalled = false
    }
}
