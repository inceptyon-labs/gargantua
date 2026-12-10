import AppKit
import Foundation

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
