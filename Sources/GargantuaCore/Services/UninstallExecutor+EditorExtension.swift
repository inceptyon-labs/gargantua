import AppKit
import Foundation

struct EditorExtensionPhaseResult {
    var results: [CleanupItemResult] = []
    var removedPaths: Set<String> = []
    var commands: [String] = []
    var reloadNote: String?
    var cliFailedFolderTrashed = false
}

extension UninstallExecutor {
    @Sendable
    public static func isEditorAppRunning(_ reference: EditorExtensionReference) -> Bool {
        let targets = Set(([reference.editorAppPath].compactMap { $0 } + reference.memberAppPaths)
            .map { URL(fileURLWithPath: $0).standardizedFileURL.path })
        guard !targets.isEmpty else { return false }
        return NSWorkspace.shared.runningApplications.contains {
            $0.bundleURL.map { targets.contains($0.standardizedFileURL.path) } == true
        }
    }

    func editorInvocations(for plan: UninstallPlan) -> [EditorCLIInvocation] {
        guard let reference = plan.app.editorExtension, plan.appBundle != nil else { return [] }
        return extensionUninstaller.invocations(for: reference)
    }

    /// Stops processes running from the planned paths (e.g. a language server),
    /// then lets the editor's CLI remove the extension so its registry stays
    /// consistent. The folder is left to the Trash step unless the CLI removed it.
    func runEditorExtensionPhase(
        plan: UninstallPlan,
        items: [RemnantItem],
        options: UninstallExecutionOptions
    ) async -> EditorExtensionPhaseResult {
        var phase = EditorExtensionPhaseResult()
        guard let reference = plan.app.editorExtension, !Task.isCancelled else { return phase }

        _ = await pathProcessTerminator.terminateProcesses(
            under: items.filter { $0.category != .spotlightRules }.map(\.path),
            timeout: options.terminationTimeout
        )
        guard let folder = plan.appBundle, !Task.isCancelled else { return phase }

        let invocations = extensionUninstaller.invocations(for: reference)
        if !invocations.isEmpty {
            phase.commands = invocations.map(\.displayCommand)
            let uninstaller = extensionUninstaller
            // Off the cooperative pool, and killed if the task is cancelled mid-run.
            let cliSucceeded = (try? await ProcessCancellation.run { uninstaller.uninstall(reference) }) ?? false
            // A false return with the folder already gone still means the editor removed it.
            if !cliSucceeded, pathExists(folder.path) { phase.cliFailedFolderTrashed = true }
            if !pathExists(folder.path) {
                phase.removedPaths.insert(folder.path)
                phase.results.append(CleanupItemResult(item: folder.toScanResult(), succeeded: true, bytesFreed: folder.size))
            }
        }
        if isEditorRunning(reference) {
            phase.reloadNote = "Reload \(reference.editorName) windows to finish removing \(plan.app.name): "
                + "the editor keeps the extension loaded until then."
        }
        return phase
    }

    @MainActor
    func emitEditorResults(_ phase: EditorExtensionPhaseResult) {
        for result in phase.results { emit(result: result, item: result.item) }
    }

    /// Items the editor's CLI removed were never in the Trash, so they get their
    /// own `.toolNative` entry instead of being recorded as trashed.
    @MainActor
    func recordAudit(
        result: CleanupResult,
        confirmationMethod: ConfirmationTier,
        editorRemovedPaths: Set<String> = []
    ) throws -> Bool {
        let succeeded = result.succeededItems
        guard !succeeded.isEmpty else { return false }

        let batches: [(items: [CleanupItemResult], method: CleanupMethod)] = [
            (succeeded.filter { !editorRemovedPaths.contains($0.item.path) }, .trash),
            (succeeded.filter { editorRemovedPaths.contains($0.item.path) }, .toolNative),
        ]
        for batch in batches where !batch.items.isEmpty {
            try auditRecorder.write(AuditEntry(
                tool: "uninstaller",
                command: "uninstall",
                files: batch.items.map { AuditFile(path: $0.item.path, size: $0.item.size) },
                safetyLevel: Self.highestSafety(in: batch.items.map(\.item)),
                confirmationMethod: confirmationMethod,
                cleanupMethod: batch.method,
                bytesFreed: CleanupResult(itemResults: batch.items, cleanupMethod: batch.method).totalFreed
            ))
        }
        return true
    }
}
