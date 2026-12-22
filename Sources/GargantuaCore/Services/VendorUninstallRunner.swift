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

    @MainActor
    public func open(bundlePath: String) async throws -> @MainActor @Sendable () -> Bool {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.addsToRecentItems = false
        let running = try await NSWorkspace.shared.openApplication(
            at: URL(fileURLWithPath: bundlePath), configuration: configuration
        )
        return { running.isTerminated }
    }
}

public enum VendorUninstallError: Error, Equatable, LocalizedError {
    case noLongerVerified(String)
    case openFailed(String, reason: String)

    public var errorDescription: String? {
        switch self {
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
    private let pathExists: @Sendable (String) -> Bool

    public init(
        finder: any VendorUninstallerFinding = VendorUninstallerFinder(),
        opener: any VendorUninstallerOpening = WorkspaceVendorUninstallerOpener(),
        auditRecorder: any UninstallAuditRecording = AuditWriter(),
        pathExists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) {
        self.finder = finder
        self.opener = opener
        self.auditRecorder = auditRecorder
        self.pathExists = pathExists
    }

    public func uninstaller(for app: AppInfo) -> VendorUninstaller? {
        finder.uninstaller(for: app)
    }

    /// Checks the uninstaller again, records the attempt, then opens it.
    @MainActor
    public func start(
        _ uninstaller: VendorUninstaller,
        plan: UninstallPlan,
        authorization: DestructiveActionAuthorization
    ) async throws -> VendorUninstallSession {
        guard authorization.surface == .uninstaller else {
            throw UninstallExecutionError.licenseBlocked(.noLicense)
        }
        let finder = finder
        let current = await Task.detached { finder.uninstaller(for: plan.app) }.value
        guard current == uninstaller else {
            throw VendorUninstallError.noLongerVerified(uninstaller.name)
        }

        // Recorded first: once the uninstaller is open it can delete at any
        // time, even if Gargantua quits.
        let id = UUID()
        try auditRecorder.write(auditEntry(id: id, plan: plan, removed: false, status: .attempted))
        do {
            let hasQuit = try await opener.open(bundlePath: uninstaller.bundlePath)
            return VendorUninstallSession(id: id, plan: plan, hasQuit: hasQuit)
        } catch {
            recordOutcome(id: id, plan: plan, removed: false)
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
        recordOutcome(id: session.id, plan: session.plan, removed: removed)
        return removed
    }

    @MainActor
    private func recordOutcome(id: UUID, plan: UninstallPlan, removed: Bool) {
        do {
            try auditRecorder.write(auditEntry(id: id, plan: plan, removed: removed, status: .completed))
        } catch {
            vendorLogger.error("Vendor uninstall audit write failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Lists only the app itself: nothing reports what else the uninstaller deleted.
    private func auditEntry(id: UUID, plan: UninstallPlan, removed: Bool, status: AuditEntryStatus) -> AuditEntry {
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
            status: status
        )
    }
}
