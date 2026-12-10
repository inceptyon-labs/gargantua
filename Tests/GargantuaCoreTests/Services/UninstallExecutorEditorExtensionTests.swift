import Foundation
import GargantuaLicensing
import Testing
@testable import GargantuaCore

@Suite("UninstallExecutor editor extensions")
struct UninstallExecutorEditorExtensionTests {
    private static let folderPath = "/Users/test/.vscode/extensions/aws.q-1.0.0"
    private static let cachePath = "/Users/test/Library/Caches/aws/toolkits/language-servers/AmazonQ"

    private struct Harness {
        let remover = SpyUninstallRemover()
        let terminator = SpyPathProcessTerminator()
        let uninstaller = SpyEditorExtensionUninstaller()
        let audit = SpyUninstallAuditRecorder()
    }

    private static func reference() -> EditorExtensionReference {
        EditorExtensionCLIUninstallerTests.reference()
    }

    @MainActor
    private static func run(
        _ h: Harness,
        plan: UninstallPlan,
        dryRun: Bool = false,
        folderExists: @escaping @Sendable (String) -> Bool = { _ in false },
        editorRunning: Bool = false
    ) async throws -> UninstallExecutionResult {
        let executor = UninstallExecutor(
            remover: h.remover,
            processTerminator: SpyProcessTerminator(),
            auditRecorder: h.audit,
            pathExists: folderExists,
            pathProcessTerminator: h.terminator,
            extensionUninstaller: h.uninstaller,
            isEditorRunning: { _ in editorRunning }
        )
        return try await executor.execute(
            plan,
            options: UninstallExecutionOptions(dryRun: dryRun, confirmationMethod: .summaryDialog),
            authorization: dryRun ? nil : .unchecked(.uninstaller)
        )
    }

    private static func plan(withFolder: Bool = true, extensionRef: EditorExtensionReference? = reference()) -> UninstallPlan {
        let app = AppInfo(
            bundleID: "ext.aws.q", name: "Amazon Q", bundlePath: folderPath,
            editorExtension: extensionRef
        )
        let folder = withFolder ? remnant("folder", path: folderPath, ruleID: "extension_folder") : nil
        return UninstallPlan(app: app, appBundle: folder, remnants: [remnant("cache", path: cachePath, ruleID: "test")])
    }

    private static func remnant(_ id: String, path: String, ruleID: String) -> RemnantItem {
        RemnantItem(
            id: id, appBundleID: "ext.aws.q", category: .caches, path: path, size: 10, safety: .review,
            confidence: 90, explanation: "t", source: SourceAttribution(name: "Q", bundleID: "ext.aws.q"),
            ruleID: ruleID
        )
    }

    @Test("dry run lists CLI commands and runs nothing")
    @MainActor
    func dryRun() async throws {
        let h = Harness()
        let result = try await Self.run(h, plan: Self.plan(), dryRun: true)
        #expect(result.editorCommands == h.uninstaller.invocationList.map(\.displayCommand))
        #expect(h.terminator.calls.isEmpty)
        #expect(h.uninstaller.uninstallCalls == 0)
        #expect(h.remover.removedPaths.isEmpty)
    }

    @Test("real run terminates processes under planned paths before trashing")
    @MainActor
    func terminatesProcesses() async throws {
        let h = Harness()
        _ = try await Self.run(h, plan: Self.plan(), folderExists: { _ in true })
        #expect(h.terminator.calls.count == 1)
        #expect(Set(h.terminator.calls[0]) == [Self.folderPath, Self.cachePath])
    }

    @Test("CLI success with the folder gone skips trashing it and counts it removed")
    @MainActor
    func cliSuccess() async throws {
        let h = Harness()
        let result = try await Self.run(h, plan: Self.plan(), folderExists: { _ in false })
        #expect(h.uninstaller.uninstallCalls == 1)
        #expect(h.remover.removedPaths == [Self.cachePath])
        #expect(result.cleanupResult.succeededItems.map(\.item.path).contains(Self.folderPath))
        #expect(result.editorCommands.count == 1)
    }

    @Test("CLI failure falls back to trashing the folder")
    @MainActor
    func cliFailure() async throws {
        let h = Harness()
        h.uninstaller.result = false
        _ = try await Self.run(h, plan: Self.plan(), folderExists: { _ in true })
        #expect(h.remover.removedPaths.contains(Self.folderPath))
    }

    @Test("CLI failure with the folder still present adds an editor note")
    @MainActor
    func cliFailureNote() async throws {
        let h = Harness()
        h.uninstaller.result = false
        let failed = try await Self.run(h, plan: Self.plan(), folderExists: { _ in true })
        #expect(failed.editorNotes.contains {
            $0 == "VS Code couldn't uninstall the extension, so Gargantua moved its folder to the Trash; VS Code will drop it on next launch."
        })
        let ok = Harness()
        let fine = try await Self.run(ok, plan: Self.plan(), folderExists: { _ in true })
        #expect(!fine.editorNotes.contains { $0.contains("couldn't uninstall") })
    }

    @Test("CLI success but folder still present trashes the folder")
    @MainActor
    func cliSuccessFolderRemains() async throws {
        let h = Harness()
        _ = try await Self.run(h, plan: Self.plan(), folderExists: { _ in true })
        #expect(h.remover.removedPaths.contains(Self.folderPath))
    }

    @Test("missing editor trashes the folder without calling the CLI")
    @MainActor
    func editorMissing() async throws {
        let h = Harness()
        h.uninstaller.invocationList = []
        let result = try await Self.run(h, plan: Self.plan(), folderExists: { _ in true })
        #expect(h.uninstaller.uninstallCalls == 0)
        #expect(h.remover.removedPaths.contains(Self.folderPath))
        #expect(result.editorCommands.isEmpty)
    }

    @Test("remnants-only plans never run the CLI")
    @MainActor
    func remnantsOnly() async throws {
        let h = Harness()
        let result = try await Self.run(h, plan: Self.plan(withFolder: false))
        #expect(h.uninstaller.uninstallCalls == 0)
        #expect(h.remover.removedPaths == [Self.cachePath])
        #expect(result.editorCommands.isEmpty)
        #expect(h.terminator.calls.count == 1)
    }

    @Test("non-extension plans never touch the new dependencies")
    @MainActor
    func appPlanUnaffected() async throws {
        let h = Harness()
        let result = try await Self.run(h, plan: Self.plan(extensionRef: nil), editorRunning: true)
        #expect(h.uninstaller.uninstallCalls == 0)
        #expect(h.terminator.calls.isEmpty)
        #expect(result.editorCommands.isEmpty)
        #expect(result.editorReloadNote == nil)
    }

    @Test("reload note appears only when the editor is running")
    @MainActor
    func reloadNote() async throws {
        let running = try await Self.run(Harness(), plan: Self.plan(), editorRunning: true)
        #expect(running.editorReloadNote?.contains("Reload VS Code windows") == true)
        let idle = try await Self.run(Harness(), plan: Self.plan(), editorRunning: false)
        #expect(idle.editorReloadNote == nil)
    }

    @Test("a cancelled task skips process termination and the CLI")
    @MainActor
    func cancelledSkips() async throws {
        let h = Harness()
        let task = Task { @MainActor in
            while !Task.isCancelled { await Task.yield() }
            return try? await Self.run(h, plan: Self.plan(), folderExists: { _ in true })
        }
        task.cancel()
        _ = await task.value
        #expect(h.terminator.calls.isEmpty)
        #expect(h.uninstaller.uninstallCalls == 0)
    }

    @Test("a folder removed by the CLI is audited as tool-native, not trash")
    @MainActor
    func cliRemovalAudit() async throws {
        let h = Harness()
        let result = try await Self.run(h, plan: Self.plan(), folderExists: { $0 != Self.folderPath })
        #expect(result.cleanupResult.itemResults.contains { $0.item.path == Self.folderPath && $0.succeeded && $0.trashURL == nil })
        let methods = h.audit.entries.map(\.cleanupMethod)
        #expect(methods.contains(.toolNative))
        #expect(h.audit.entries.filter { $0.cleanupMethod == .trash }.allSatisfy { !$0.files.map(\.path).contains(Self.folderPath) })
    }

    @Test("CLI failure with the folder already gone is recorded as editor-removed")
    @MainActor
    func cliFalseFolderGone() async throws {
        let h = Harness()
        h.uninstaller.result = false
        let result = try await Self.run(h, plan: Self.plan(), folderExists: { $0 != Self.folderPath })
        #expect(result.editorRemovedPaths == [Self.folderPath])
        #expect(!h.remover.removedPaths.contains(Self.folderPath))
        #expect(result.editorNotes.contains("VS Code removed the extension folder itself, so it isn't in the Trash."))
    }

    @Test("a folder the editor didn't remove is not listed as editor-removed")
    @MainActor
    func trashedNotEditorRemoved() async throws {
        let result = try await Self.run(Harness(), plan: Self.plan(), folderExists: { _ in true })
        #expect(result.editorRemovedPaths.isEmpty)
        #expect(result.editorNotes.isEmpty)
    }

    @Test("a privileged preflight failure leaves the editor step unrun")
    @MainActor
    func preflightBeforeEditorStep() async throws {
        let h = Harness()
        let helperItem = Self.remnant("daemon", path: "/Library/LaunchDaemons/x.plist", ruleID: "test")
        let base = Self.plan()
        let plan = UninstallPlan(app: base.app, appBundle: base.appBundle, remnants: base.remnants + [helperItem])
        await #expect(throws: UninstallExecutionError.self) {
            _ = try await Self.run(h, plan: plan, folderExists: { _ in true })
        }
        #expect(h.uninstaller.uninstallCalls == 0)
        #expect(h.terminator.calls.isEmpty)
    }
}
