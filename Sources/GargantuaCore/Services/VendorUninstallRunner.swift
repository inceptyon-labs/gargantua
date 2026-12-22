import AppKit
import Foundation
import GargantuaLicensing
import os

private let vendorLogger = Logger(subsystem: "com.gargantua.core", category: "VendorUninstallRunner")

public protocol VendorUninstallerOpening: Sendable {
    /// Opens the uninstaller as a normal app and returns a check for whether it has quit.
    @MainActor
    func open(bundlePath: String) async throws -> @MainActor @Sendable () -> Bool
}

public struct WorkspaceVendorUninstallerOpener: VendorUninstallerOpening {
    public init() {}

    static var configuration: NSWorkspace.OpenConfiguration {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.addsToRecentItems = false
        // All of Adobe's uninstallers share one bundle ID. By default macOS may
        // switch to another one that is already running.
        configuration.allowsRunningApplicationSubstitution = false
        return configuration
    }

    @MainActor
    public func open(bundlePath: String) async throws -> @MainActor @Sendable () -> Bool {
        let running = try await NSWorkspace.shared.openApplication(
            at: URL(fileURLWithPath: bundlePath), configuration: Self.configuration
        )
        return { running.isTerminated }
    }
}

public enum VendorUninstallError: Error, Equatable, LocalizedError {
    case appProtected(String, reason: String)
    case appMissing(String)
    case noLongerVerified(String)
    case openFailed(String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .appProtected(let app, let reason):
            "The uninstaller wasn't opened because \(app) is protected: \(reason)"
        case .appMissing(let app):
            "\(app) is no longer where it was found, so its uninstaller wasn't opened. Rescan to update the list."
        case .noLongerVerified(let name):
            "\(name) changed since it was found, or its signature can't be verified. It wasn't opened."
        case .openFailed(let name, let reason):
            "\(name) couldn't be opened: \(reason)"
        }
    }
}

/// One run of a vendor's uninstaller, from opening it until `finish`.
public struct VendorUninstallSession: Sendable {
    /// Also the audit entry's ID, so the attempt and its outcome read as one operation.
    let id: UUID
    let plan: UninstallPlan
    let uninstaller: VendorUninstaller
    let hasQuit: @MainActor @Sendable () -> Bool
}

/// Opens an app's own uninstaller and records what came of it.
///
/// The uninstaller runs as the user and asks for admin rights itself. It never
/// goes through Gargantua's root helper.
public final class VendorUninstallRunner: Sendable {
    private let finder: any VendorUninstallerFinding
    private let opener: any VendorUninstallerOpening
    private let auditRecorder: any UninstallAuditRecording
    private let protectedRoots: @Sendable () -> ProtectedRootPolicy
    private let pathExists: @Sendable (String) -> Bool

    public init(
        finder: any VendorUninstallerFinding = VendorUninstallerFinder(),
        opener: any VendorUninstallerOpening = WorkspaceVendorUninstallerOpener(),
        auditRecorder: any UninstallAuditRecording = AuditWriter(),
        protectedRoots: @escaping @Sendable () -> ProtectedRootPolicy = { .loadDefault() },
        pathExists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) {
        self.finder = finder
        self.opener = opener
        self.auditRecorder = auditRecorder
        self.protectedRoots = protectedRoots
        self.pathExists = pathExists
    }

    /// Nil for a protected app, which Gargantua's own uninstall refuses to remove too.
    public func uninstaller(for app: AppInfo) -> VendorUninstaller? {
        protectionReason(for: app) == nil ? finder.uninstaller(for: app) : nil
    }

    /// Loaded each time, so a root protected in Settings since the last check counts.
    private func protectionReason(for app: AppInfo) -> String? {
        protectedRoots().protectionReason(for: URL(fileURLWithPath: app.bundlePath))
    }

    /// Checks the app and its uninstaller again, records the attempt, then opens it.
    @MainActor
    public func start(
        _ uninstaller: VendorUninstaller,
        plan: UninstallPlan,
        authorization: DestructiveActionAuthorization
    ) async throws -> VendorUninstallSession {
        guard authorization.surface == .uninstaller else {
            throw UninstallExecutionError.licenseBlocked(.noLicense)
        }
        let app = plan.app
        // Otherwise an app that was already gone would read as uninstalled.
        guard pathExists(app.bundlePath) else { throw VendorUninstallError.appMissing(app.name) }
        let (protection, current) = await Task.detached { [self] in
            (protectionReason(for: app), finder.uninstaller(for: app))
        }.value
        if let protection { throw VendorUninstallError.appProtected(app.name, reason: protection) }
        guard current == uninstaller else {
            throw VendorUninstallError.noLongerVerified(uninstaller.name)
        }

        // Recorded first: once the uninstaller is open it can delete at any
        // time, even if Gargantua quits.
        let id = UUID()
        try auditRecorder.write(auditEntry(id: id, plan: plan, uninstaller: uninstaller, removed: false, status: .attempted))
        do {
            let hasQuit = try await opener.open(bundlePath: uninstaller.bundlePath)
            return VendorUninstallSession(id: id, plan: plan, uninstaller: uninstaller, hasQuit: hasQuit)
        } catch {
            recordOutcome(id: id, plan: plan, uninstaller: uninstaller, removed: false)
            throw VendorUninstallError.openFailed(uninstaller.name, reason: error.localizedDescription)
        }
    }

    /// The only sign of success. Some uninstallers quit early and leave the
    /// work to another process.
    public func appIsGone(_ session: VendorUninstallSession) -> Bool {
        !pathExists(session.plan.app.bundlePath)
    }

    /// Records the outcome and returns whether the app is gone.
    @MainActor
    public func finish(_ session: VendorUninstallSession) -> Bool {
        let removed = appIsGone(session)
        recordOutcome(id: session.id, plan: session.plan, uninstaller: session.uninstaller, removed: removed)
        return removed
    }

    @MainActor
    private func recordOutcome(id: UUID, plan: UninstallPlan, uninstaller: VendorUninstaller, removed: Bool) {
        do {
            try auditRecorder.write(
                auditEntry(id: id, plan: plan, uninstaller: uninstaller, removed: removed, status: .completed)
            )
        } catch {
            vendorLogger.error("Vendor uninstall audit write failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Lists only the app itself: nothing reports what else the uninstaller deleted.
    private func auditEntry(
        id: UUID, plan: UninstallPlan, uninstaller: VendorUninstaller, removed: Bool, status: AuditEntryStatus
    ) -> AuditEntry {
        let size = plan.appBundle?.size ?? plan.app.sizeOnDisk ?? 0
        return AuditEntry(
            id: id,
            tool: "uninstaller",
            command: "vendor-uninstaller",
            files: removed || status == .attempted ? [AuditFile(path: plan.app.bundlePath, size: size)] : [],
            safetyLevel: plan.appBundle?.safety ?? .review,
            confirmationMethod: .summaryDialog,
            cleanupMethod: .toolNative,
            bytesFreed: removed ? size : 0,
            // The outcome replaces the attempt when the log is read, and lists no files if the app is still there.
            commandArguments: [uninstaller.bundlePath, plan.app.bundlePath],
            status: status
        )
    }
}
