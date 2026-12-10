import AppKit
import Foundation
import GargantuaLicensing
import os

private let uninstallLogger = Logger(subsystem: "com.gargantua.core", category: "UninstallExecutor")

/// Capability token passed to privileged uninstall helpers.
///
/// Holding one is the authorization: the initializer is private, so a value
/// exists only through `privilegedHelperApproved` (production; the helper
/// checks its own approval when called) and `authorizedForTesting`.
public struct UninstallAuthorization: Sendable {
    private init() {}

    public static let privilegedHelperApproved = UninstallAuthorization()
    static let authorizedForTesting = UninstallAuthorization()
}

/// Execution options for an uninstall plan.
public struct UninstallExecutionOptions: Sendable {
    public let dryRun: Bool
    public let includeProtectedItems: Bool
    public let confirmationMethod: ConfirmationTier
    public let cleanupMethod: CleanupMethod
    public let authorization: UninstallAuthorization?
    public let terminationTimeout: TimeInterval

    public init(
        dryRun: Bool = false,
        includeProtectedItems: Bool = false,
        confirmationMethod: ConfirmationTier,
        cleanupMethod: CleanupMethod = .trash,
        authorization: UninstallAuthorization? = nil,
        terminationTimeout: TimeInterval = 3
    ) {
        self.dryRun = dryRun
        self.includeProtectedItems = includeProtectedItems
        self.confirmationMethod = confirmationMethod
        self.cleanupMethod = cleanupMethod
        self.authorization = authorization
        self.terminationTimeout = terminationTimeout
    }
}

/// Aggregate result of executing an uninstall plan.
public struct UninstallExecutionResult: Sendable {
    public let cleanupResult: CleanupResult
    public let dryRun: Bool
    public let privilegedItems: [ScanResult]
    public let auditWritten: Bool
    /// Editor CLI commands that were (or, on a dry run, would be) run.
    public let editorCommands: [String]
    /// Shown when the editor is still running and keeps the extension loaded.
    public let editorReloadNote: String?
    /// Paths the editor's CLI removed itself; they never went to the Trash.
    public let editorRemovedPaths: [String]
    /// Display name of the editor behind `editorRemovedPaths`.
    public let editorName: String?
    /// The editor's CLI failed and the extension folder was left for the Trash step.
    public let editorCLIFailed: Bool

    /// Summary notes about editor extension handling, in display order.
    public var editorNotes: [String] {
        var notes: [String] = []
        if !editorRemovedPaths.isEmpty, let editorName {
            notes.append("\(editorName) removed the extension folder itself, so it isn't in the Trash.")
        }
        if editorCLIFailed, let editorName {
            notes.append("\(editorName) couldn't uninstall the extension, so Gargantua moved its folder to the Trash; "
                + "\(editorName) will drop it on next launch.")
        }
        if let editorReloadNote { notes.append(editorReloadNote) }
        return notes
    }

    public init(
        cleanupResult: CleanupResult,
        dryRun: Bool,
        privilegedItems: [ScanResult],
        auditWritten: Bool,
        editorCommands: [String] = [],
        editorReloadNote: String? = nil,
        editorRemovedPaths: [String] = [],
        editorName: String? = nil,
        editorCLIFailed: Bool = false
    ) {
        self.cleanupResult = cleanupResult
        self.dryRun = dryRun
        self.privilegedItems = privilegedItems
        self.auditWritten = auditWritten
        self.editorCommands = editorCommands
        self.editorReloadNote = editorReloadNote
        self.editorRemovedPaths = editorRemovedPaths
        self.editorName = editorName
        self.editorCLIFailed = editorCLIFailed
    }
}

public enum UninstallExecutionError: Error, Equatable, LocalizedError {
    case protectedItemsRequireFullModalOverride
    case authorizationRequired
    case unsupportedCleanupMethod(CleanupMethod)
    case licenseBlocked(BlockReason)

    public var errorDescription: String? {
        switch self {
        case .protectedItemsRequireFullModalOverride:
            "Protected uninstall items require explicit full-modal confirmation."
        case .authorizationRequired:
            "Admin authorization is required to remove privileged uninstall items."
        case .unsupportedCleanupMethod(let method):
            "Uninstall execution supports Trash-first cleanup only, not \(method.rawValue)."
        case .licenseBlocked(.trialExpired):
            "Your Gargantua trial has ended. Activate a license to keep uninstalling apps."
        case .licenseBlocked(.noLicense):
            "Activate a Gargantua license to uninstall apps."
        }
    }
}

public protocol UninstallRemoving: AnyObject, Sendable {
    /// - Parameter authorization: Proof the license gate allowed this uninstall.
    ///   The caller of `UninstallExecutor.execute` mints it once and the
    ///   executor threads it through here.
    /// - Parameter includeProtectedItems: `true` only on the full-modal unlock
    ///   path, where `validateProtection` has already required the override.
    @MainActor
    func moveToTrash(
        _ item: ScanResult,
        includeProtectedItems: Bool,
        authorization: DestructiveActionAuthorization
    ) async -> CleanupItemResult
}

public protocol PrivilegedUninstallHelping: AnyObject, Sendable {
    @MainActor
    func movePrivilegedItemsToTrash(
        _ request: PrivilegedUninstallRequest,
        authorization: UninstallAuthorization
    ) async -> [CleanupItemResult]
}

public protocol RunningApplicationTerminating: AnyObject, Sendable {
    @MainActor
    func terminateRunningApplications(bundleIdentifier: String, timeout: TimeInterval) async -> Bool
}

public protocol UninstallAuditRecording: AnyObject, Sendable {
    @MainActor
    func write(_ entry: AuditEntry) throws
}

extension AuditWriter: UninstallAuditRecording {}

/// Executes an `UninstallPlan` — test seam for the Smart Uninstaller UI.
public protocol UninstallExecuting: Sendable {
    /// - Parameter authorization: Proof the license gate allowed this uninstall.
    ///   `nil` is accepted only for `options.dryRun`, which touches nothing; a
    ///   real run without a token throws `UninstallExecutionError.licenseBlocked`.
    @MainActor
    func execute(
        _ plan: UninstallPlan,
        options: UninstallExecutionOptions,
        authorization: DestructiveActionAuthorization?
    ) async throws -> UninstallExecutionResult
}

/// Executes a Smart Uninstaller plan.
///
/// This layer is intentionally Trash-first. Non-privileged files use the shared
/// direct Trash mover with an `NSWorkspace.recycle` fallback; launch daemons and
/// privileged helpers are delegated to an authorized helper boundary because
/// app-sandboxed code cannot remove them.
public final class UninstallExecutor: UninstallExecuting, Sendable {
    private let remover: any UninstallRemoving
    private let privilegedHelper: (any PrivilegedUninstallHelping)?
    private let processTerminator: any RunningApplicationTerminating
    let auditRecorder: any UninstallAuditRecording
    private let observer: (any ScanProgressObserving)?
    let pathExists: @Sendable (String) -> Bool
    private let isWritablePath: @Sendable (String) -> Bool
    let spotlightRuleRemover: any SpotlightRuleRemoving
    let pathProcessTerminator: any PathProcessTerminating
    let extensionUninstaller: any EditorExtensionUninstalling
    let isEditorRunning: @Sendable (EditorExtensionReference) -> Bool

    public init(
        remover: any UninstallRemoving = WorkspaceUninstallRemover(),
        privilegedHelper: (any PrivilegedUninstallHelping)? = nil,
        processTerminator: any RunningApplicationTerminating = WorkspaceRunningApplicationTerminator(),
        auditRecorder: any UninstallAuditRecording = AuditWriter(),
        observer: (any ScanProgressObserving)? = nil,
        pathExists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
        isWritablePath: @escaping @Sendable (String) -> Bool = { FileManager.default.isWritableFile(atPath: $0) },
        spotlightRuleRemover: any SpotlightRuleRemoving = StoreSpotlightRuleRemover(),
        pathProcessTerminator: any PathProcessTerminating = DefaultPathProcessTerminator(),
        extensionUninstaller: any EditorExtensionUninstalling = EditorExtensionCLIUninstaller(),
        isEditorRunning: @escaping @Sendable (EditorExtensionReference) -> Bool = UninstallExecutor.isEditorAppRunning
    ) {
        self.remover = remover
        self.privilegedHelper = privilegedHelper
        self.processTerminator = processTerminator
        self.auditRecorder = auditRecorder
        self.observer = observer
        self.pathExists = pathExists
        self.isWritablePath = isWritablePath
        self.spotlightRuleRemover = spotlightRuleRemover
        self.pathProcessTerminator = pathProcessTerminator
        self.extensionUninstaller = extensionUninstaller
        self.isEditorRunning = isEditorRunning
    }

    /// Return a copy with a progress observer attached.
    public func withObserver(_ observer: any ScanProgressObserving) -> UninstallExecutor {
        UninstallExecutor(
            remover: remover,
            privilegedHelper: privilegedHelper,
            processTerminator: processTerminator,
            auditRecorder: auditRecorder,
            observer: observer,
            pathExists: pathExists,
            isWritablePath: isWritablePath,
            spotlightRuleRemover: spotlightRuleRemover,
            pathProcessTerminator: pathProcessTerminator,
            extensionUninstaller: extensionUninstaller,
            isEditorRunning: isEditorRunning
        )
    }

    @MainActor
    public func execute(
        _ plan: UninstallPlan,
        options: UninstallExecutionOptions,
        authorization: DestructiveActionAuthorization?
    ) async throws -> UninstallExecutionResult {
        guard options.cleanupMethod == .trash else {
            throw UninstallExecutionError.unsupportedCleanupMethod(options.cleanupMethod)
        }

        let items = plan.allItems
        let scanItems = items.map { $0.toScanResult() }
        if options.dryRun {
            return dryRunResult(items: scanItems, editorCommands: editorInvocations(for: plan).map(\.displayCommand))
        }

        // A real run destroys files, so the caller has to prove the license
        // gate allowed it. Dry runs returned above and stay open to everyone.
        //
        // The hardcoded `.noLicense` is fine because this is a programming-error
        // guard, not the user-facing block path: a caller that reached here with
        // no token (or one minted for another surface) never consulted the gate,
        // so there is no real reason to report. Users hit
        // `SmartUninstallerViewModel.uninstallAuthorization()`, which throws
        // first with the gate's actual `BlockReason`.
        guard let authorization, authorization.surface == .uninstaller else {
            throw UninstallExecutionError.licenseBlocked(.noLicense)
        }

        try validateProtection(for: items, options: options)

        if plan.app.isRunning, scanItems.contains(where: { $0.path == plan.app.bundlePath }) {
            _ = await processTerminator.terminateRunningApplications(
                bundleIdentifier: plan.app.bundleID,
                timeout: options.terminationTimeout
            )
        }

        // Spotlight-rule remnants are preference entries, not files — partition
        // them out before the Trash/privileged split so they never reach
        // `moveToTrash`, then remove them through cfprefsd below.
        let spotlightRemnants = items.filter { $0.category == .spotlightRules }
        let candidateItems = items.filter { $0.category != .spotlightRules }.map { $0.toScanResult() }
        // Preflight first so a throw leaves nothing half-done.
        let authorizedHelper = try preflightPrivilegedHelper(
            for: candidateItems.filter(requiresPrivilegedHelper),
            options: options
        )

        // Editor extensions: stop processes running from the planned paths
        // (e.g. a language server), then let the editor's CLI remove the
        // extension so its registry stays consistent.
        let editorPhase = await runEditorExtensionPhase(plan: plan, items: items, options: options)
        let fileScanItems = candidateItems.filter { !editorPhase.removedPaths.contains($0.path) }
        let privileged = fileScanItems.filter(requiresPrivilegedHelper)
        let ordinary = fileScanItems.filter { !requiresPrivilegedHelper($0) }

        // A halt (task cancellation) stops before the next item and skips the
        // Spotlight and admin-helper phases; what already ran is kept and audited.
        var itemResults: [CleanupItemResult] = editorPhase.results
        emitEditorResults(editorPhase)
        for item in ordinary {
            if Task.isCancelled { break }
            let result = await remover.moveToTrash(
                item,
                includeProtectedItems: options.includeProtectedItems && options.confirmationMethod == .fullModal,
                authorization: authorization
            )
            emit(result: result, item: item)
            itemResults.append(result)
        }

        if !Task.isCancelled {
            itemResults.append(contentsOf: removeSpotlightRules(spotlightRemnants))
        }

        if let authorizedHelper, !Task.isCancelled {
            let request = PrivilegedUninstallRequest(planID: plan.id, scanResults: privileged)
            let privilegedResults = await authorizedHelper.helper.movePrivilegedItemsToTrash(
                request,
                authorization: authorizedHelper.authorization
            )
            let merged = Self.keepingOriginalItems(privilegedResults, originals: privileged)
            for (item, result) in zip(privileged, merged) {
                emit(result: result, item: item)
            }
            itemResults.append(contentsOf: merged)
        }

        let cleanupResult = CleanupResult(itemResults: itemResults, cleanupMethod: .trash)
        // The items are already in the Trash. A failed audit write must not
        // turn that into a thrown error, which reported a completed uninstall
        // as failed; it's surfaced through `auditWritten` instead.
        let auditWritten: Bool
        do {
            auditWritten = try recordAudit(
                result: cleanupResult,
                confirmationMethod: options.confirmationMethod,
                editorRemovedPaths: editorPhase.removedPaths
            )
        } catch {
            uninstallLogger.error("Uninstall audit write failed: \(error.localizedDescription, privacy: .public)")
            auditWritten = false
        }

        return UninstallExecutionResult(
            cleanupResult: cleanupResult,
            dryRun: false,
            privilegedItems: privileged,
            auditWritten: auditWritten,
            editorCommands: editorPhase.commands,
            editorReloadNote: editorPhase.reloadNote,
            editorRemovedPaths: editorPhase.removedPaths.sorted(),
            editorName: plan.app.editorExtension?.editorName,
            editorCLIFailed: editorPhase.cliFailedFolderTrashed
        )
    }

    private func preflightPrivilegedHelper(
        for items: [ScanResult],
        options: UninstallExecutionOptions
    ) throws -> (helper: any PrivilegedUninstallHelping, authorization: UninstallAuthorization)? {
        guard !items.isEmpty else { return nil }
        guard let authorization = options.authorization else {
            throw UninstallExecutionError.authorizationRequired
        }
        guard let privilegedHelper else {
            throw UninstallExecutionError.authorizationRequired
        }
        return (privilegedHelper, authorization)
    }

    /// The helper client rebuilds items from the wire shape (always protected,
    /// no explanation). Hand back the original scan items so the summary and
    /// its retry see the tier the user actually confirmed.
    private static func keepingOriginalItems(
        _ results: [CleanupItemResult],
        originals: [ScanResult]
    ) -> [CleanupItemResult] {
        let byID = Dictionary(originals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return results.map { result in
            guard let original = byID[result.item.id] else { return result }
            return CleanupItemResult(item: original, succeeded: result.succeeded, trashURL: result.trashURL, error: result.error)
        }
    }

    private func validateProtection(
        for items: [RemnantItem],
        options: UninstallExecutionOptions
    ) throws {
        let hasProtected = items.contains { $0.safety == .protected_ }
        guard !hasProtected || (options.includeProtectedItems && options.confirmationMethod == .fullModal) else {
            throw UninstallExecutionError.protectedItemsRequireFullModalOverride
        }
    }

    private func dryRunResult(items: [ScanResult], editorCommands: [String]) -> UninstallExecutionResult {
        let itemResults = items.map { item in
            CleanupItemResult(item: item, succeeded: true)
        }
        return UninstallExecutionResult(
            cleanupResult: CleanupResult(itemResults: itemResults, cleanupMethod: .trash),
            dryRun: true,
            privilegedItems: items.filter(requiresPrivilegedHelper),
            auditWritten: false,
            editorCommands: editorCommands
        )
    }

    @MainActor
    static func highestSafety(in items: [ScanResult]) -> SafetyLevel {
        items.reduce(SafetyLevel.safe) { current, item in
            switch (current, item.safety) {
            case (.protected_, _), (_, .protected_): .protected_
            case (.review, _), (_, .review): .review
            default: .safe
            }
        }
    }

    private func requiresPrivilegedHelper(_ item: ScanResult) -> Bool {
        item.category == RemnantCategory.launchDaemons.rawValue
            || item.category == RemnantCategory.helpers.rawValue
            || item.path.hasPrefix("/Library/LaunchDaemons/")
            || item.path.hasPrefix("/Library/PrivilegedHelperTools/")
            || isNonWritableApplicationsBundle(item)
    }

    private func isNonWritableApplicationsBundle(_ item: ScanResult) -> Bool {
        item.path.hasPrefix("/Applications/")
            && item.path.hasSuffix(".app")
            && pathExists(item.path)
            && !isWritablePath(item.path)
    }

    func emit(result: CleanupItemResult, item: ScanResult) {
        guard let observer else { return }
        if result.succeeded {
            observer.didEmit(ScanProgressEvent(
                path: item.path,
                outcome: .match,
                bytes: item.size
            ))
        } else {
            observer.didEmit(ScanProgressEvent(
                path: item.path,
                outcome: .failed(reason: result.error ?? "unknown error")
            ))
        }
    }
}

public final class WorkspaceUninstallRemover: UninstallRemoving {
    private let cleanupEngine: CleanupEngine

    public init(cleanupEngine: CleanupEngine = CleanupEngine()) {
        self.cleanupEngine = cleanupEngine
    }

    @MainActor
    public func moveToTrash(
        _ item: ScanResult,
        includeProtectedItems: Bool,
        authorization: DestructiveActionAuthorization
    ) async -> CleanupItemResult {
        let result = await cleanupEngine.clean(
            [item],
            method: .trash,
            includeProtectedItems: includeProtectedItems,
            authorization: authorization
        )
        return result.itemResults.first ?? CleanupItemResult(
            item: item,
            succeeded: false,
            error: "Cleanup engine returned no result."
        )
    }
}

public final class WorkspaceRunningApplicationTerminator: RunningApplicationTerminating {
    public init() {}

    @MainActor
    public func terminateRunningApplications(bundleIdentifier: String, timeout: TimeInterval) async -> Bool {
        var apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        if apps.isEmpty {
            // The identifier may name an app by display or executable name (a
            // skip_if_process_running entry such as `Simulator`); match the way
            // DefaultRunningProcessChecker does.
            let needle = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            apps = needle.isEmpty ? [] : NSWorkspace.shared.runningApplications.filter { app in
                app.localizedName?.lowercased() == needle
                    || app.executableURL?.deletingPathExtension().lastPathComponent.lowercased() == needle
            }
        }
        guard !apps.isEmpty else {
            // No app matches, but it may name a command-line tool (such as `codex`),
            // which can't be quit from here. Report failure while it runs so the
            // caller keeps its items locked.
            return !DefaultRunningProcessChecker().isRunning(identifier: bundleIdentifier)
        }

        for app in apps where !app.isTerminated {
            app.terminate()
        }

        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if apps.allSatisfy(\.isTerminated) { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        for app in apps where !app.isTerminated {
            app.forceTerminate()
        }

        return apps.allSatisfy(\.isTerminated)
    }
}
