import Foundation
import GargantuaLicensing
@testable import GargantuaCore

@MainActor
final class SpyUninstallRemover: UninstallRemoving {
    private(set) var removedPaths: [String] = []

    func moveToTrash(
        _ item: ScanResult,
        includeProtectedItems _: Bool,
        authorization _: DestructiveActionAuthorization
    ) async -> CleanupItemResult {
        removedPaths.append(item.path)
        return CleanupItemResult(
            item: item,
            succeeded: true,
            trashURL: URL(fileURLWithPath: "/Users/test/.Trash/\(item.id)")
        )
    }
}

@MainActor
final class SpyPrivilegedUninstallHelper: PrivilegedUninstallHelping {
    private(set) var removedPaths: [String] = []
    private(set) var requests: [PrivilegedUninstallRequest] = []

    func movePrivilegedItemsToTrash(
        _ request: PrivilegedUninstallRequest,
        authorization: UninstallAuthorization
    ) async -> [CleanupItemResult] {
        requests.append(request)
        removedPaths.append(contentsOf: request.items.map(\.path))
        return request.items.map { item in
            let scanResult = ScanResult(
                id: item.id,
                name: URL(fileURLWithPath: item.path).lastPathComponent,
                path: item.path,
                size: item.size,
                safety: .review,
                confidence: 100,
                explanation: "Privileged test result",
                source: SourceAttribution(name: "Demo", bundleID: "com.example.Demo"),
                category: item.category
            )
            return CleanupItemResult(
                item: scanResult,
                succeeded: true,
                trashURL: URL(fileURLWithPath: "/Users/test/.Trash/\(item.id)")
            )
        }
    }
}

@MainActor
final class SpyProcessTerminator: RunningApplicationTerminating {
    private(set) var terminatedBundleIDs: [String] = []

    func terminateRunningApplications(bundleIdentifier: String, timeout: TimeInterval) async -> Bool {
        terminatedBundleIDs.append(bundleIdentifier)
        return true
    }
}

@MainActor
final class SpyUninstallAuditRecorder: UninstallAuditRecording {
    private(set) var entries: [AuditEntry] = []

    func write(_ entry: AuditEntry) throws {
        entries.append(entry)
    }
}

final class SpySpotlightRuleRemover: SpotlightRuleRemoving, @unchecked Sendable {
    private(set) var removed: [String] = []
    var error: Error?

    func remove(bundleID: String) throws {
        if let error { throw error }
        removed.append(bundleID)
    }
}

final class SpyPathProcessTerminator: PathProcessTerminating, @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [[String]] = []

    var calls: [[String]] { lock.withLock { _calls } }

    func terminateProcesses(under paths: [String], timeout _: TimeInterval) async -> [Int32] {
        lock.withLock { _calls.append(paths) }
        return []
    }

    func processes(under _: [String]) -> [RawProcessSample] { [] }
}

final class SpyEditorExtensionUninstaller: EditorExtensionUninstalling, @unchecked Sendable {
    private let lock = NSLock()
    private var _uninstallCalls = 0
    var result = true
    var invocationList: [EditorCLIInvocation] = [
        EditorCLIInvocation(
            executable: URL(fileURLWithPath: "/Applications/Code.app/Contents/Resources/app/bin/code"),
            arguments: ["--uninstall-extension", "amazonwebservices.amazon-q-vscode"]
        ),
    ]
    /// Called inside `uninstall`, e.g. to simulate the CLI deleting the folder.
    var onUninstall: (@Sendable () -> Void)?

    var uninstallCalls: Int { lock.withLock { _uninstallCalls } }

    func invocations(for _: EditorExtensionReference) -> [EditorCLIInvocation] { invocationList }

    func uninstall(_: EditorExtensionReference) -> Bool {
        lock.withLock { _uninstallCalls += 1 }
        onUninstall?()
        return result
    }
}
