import Foundation

struct EditorExtensionPhaseResult {
    var results: [CleanupItemResult] = []
    var removedPaths: Set<String> = []
    var commands: [String] = []
    var reloadNote: String?
}

extension UninstallExecutor {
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
        guard let reference = plan.app.editorExtension else { return phase }

        _ = await pathProcessTerminator.terminateProcesses(
            under: items.filter { $0.category != .spotlightRules }.map(\.path),
            timeout: options.terminationTimeout
        )
        guard let folder = plan.appBundle else { return phase }

        let invocations = extensionUninstaller.invocations(for: reference)
        if !invocations.isEmpty {
            phase.commands = invocations.map(\.displayCommand)
            if extensionUninstaller.uninstall(reference), !pathExists(folder.path) {
                phase.removedPaths.insert(folder.path)
                phase.results.append(CleanupItemResult(
                    item: folder.toScanResult(),
                    succeeded: true,
                    bytesFreed: folder.size
                ))
            }
        }
        if isEditorRunning(reference) {
            phase.reloadNote = "Reload \(reference.editorName) windows to finish removing \(plan.app.name): "
                + "the editor keeps the extension loaded until then."
        }
        return phase
    }
}
