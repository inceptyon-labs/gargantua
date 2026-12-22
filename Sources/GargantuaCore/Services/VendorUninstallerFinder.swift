import Foundation

public protocol VendorUninstallerFinding: Sendable {
    /// The app's own uninstaller, or nil when there is none, it can't be
    /// trusted, or more than one qualifies.
    func uninstaller(for app: AppInfo) -> VendorUninstaller?
}

/// Looks for uninstaller apps inside an app's bundle and in the folder next to it.
public struct VendorUninstallerFinder: VendorUninstallerFinding {
    /// Deep enough for `Contents/Library/LaunchAgents/Name.app`.
    private static let maxBundleDepth = 3

    private struct Candidate {
        let name: String
        let url: URL
    }

    private let verifier: any TeamSignatureVerifying

    public init(verifier: any TeamSignatureVerifying = DefaultCodeSignatureVerifier()) {
        self.verifier = verifier
    }

    public func uninstaller(for app: AppInfo) -> VendorUninstaller? {
        guard !app.isEditorExtension, !app.isRemnantsOnly, !app.isSystemApp,
              app.signatureValid == true, let team = app.teamIdentifier,
              !VendorUninstallerMatcher.isUninstallerName(VendorUninstallerMatcher.fileName(of: app.bundlePath)),
              // Still the app that was scanned, not moved or replaced since.
              info(of: URL(fileURLWithPath: app.bundlePath))?["CFBundleIdentifier"] as? String == app.bundleID
        else { return nil }

        var found: [String: VendorUninstaller] = [:]
        for candidate in bundledCandidates(of: app) + neighboringCandidates(of: app) {
            guard found[candidate.url.path] == nil,
                  candidate.url.path != app.bundlePath,
                  !isBackgroundOnly(candidate.url),
                  let developer = verifier.developerName(ofBundle: candidate.url, signedBy: team)
            else { continue }
            found[candidate.url.path] = VendorUninstaller(
                bundlePath: candidate.url.path, name: candidate.name, developerName: developer
            )
        }
        return found.count == 1 ? found.values.first : nil
    }

    private func bundledCandidates(of app: AppInfo) -> [Candidate] {
        let contents = URL(fileURLWithPath: app.bundlePath).appendingPathComponent("Contents", isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(
            at: contents, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else { return [] }

        let appNames = VendorUninstallerMatcher.names(of: app)
        var candidates: [Candidate] = []
        while let url = enumerator.nextObject() as? URL {
            // Called on a file, skipDescendants() skips the next folder instead.
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
            // Folders with an extension are frameworks, plug-ins and other apps.
            if enumerator.level >= Self.maxBundleDepth || !url.pathExtension.isEmpty {
                enumerator.skipDescendants()
            }
            guard url.pathExtension == "app" else { continue }
            if let candidate = candidate(at: url, appNames: appNames) { candidates.append(candidate) }
        }
        return candidates
    }

    private func neighboringCandidates(of app: AppInfo) -> [Candidate] {
        let folder = URL(fileURLWithPath: app.bundlePath).deletingLastPathComponent()
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let appNames = VendorUninstallerMatcher.names(of: app)
        let candidates = entries.compactMap { candidate(at: folder.appendingPathComponent($0), appNames: appNames) }
        guard !candidates.isEmpty else { return [] }

        let appFile = (app.bundlePath as NSString).lastPathComponent
        let otherNames = entries.filter {
            $0.hasSuffix(".app") && $0 != appFile && !VendorUninstallerMatcher.isUninstallerName($0)
        }.flatMap { names(ofBundle: folder.appendingPathComponent($0)) }
        // One that also fits a neighbor may remove both.
        return candidates.filter { !VendorUninstallerMatcher.matches(uninstallerName: $0.name, appNames: otherNames) }
    }

    private func candidate(at url: URL, appNames: [String]) -> Candidate? {
        let name = VendorUninstallerMatcher.fileName(of: url.path)
        guard VendorUninstallerMatcher.isUninstallerName(name),
              VendorUninstallerMatcher.matches(uninstallerName: name, appNames: appNames),
              let bundle = resolvedBundle(at: url),
              // An alias can be labeled for one version and open another's uninstaller.
              bundle.lastPathComponent == url.lastPathComponent || !names(ofBundle: bundle).contains(where: {
                  VendorUninstallerMatcher.namesOtherProduct($0, appNames: appNames)
              })
        else { return nil }
        return Candidate(name: name, url: bundle)
    }

    /// Follows Finder aliases (Adobe's uninstallers are these) and symlinks to an `.app`.
    private func resolvedBundle(at url: URL) -> URL? {
        var target = url
        if (try? url.resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true {
            guard let resolved = try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting]) else {
                return nil
            }
            target = resolved
        }
        target = target.resolvingSymlinksInPath()
        return target.pathExtension == "app" ? target : nil
    }

    /// A background-only helper has no window to open. Grammarly's runs itself
    /// when the app is moved to the Trash.
    private func isBackgroundOnly(_ bundle: URL) -> Bool {
        guard let info = info(of: bundle) else { return true }
        return (info["LSBackgroundOnly"] as? NSNumber)?.boolValue
            ?? (info["LSBackgroundOnly"] as? NSString)?.boolValue
            ?? false
    }

    /// The same names the app list reads: file name, bundle name and display name.
    private func names(ofBundle bundle: URL) -> [String] {
        let info = info(of: bundle)
        return [
            VendorUninstallerMatcher.fileName(of: bundle.path),
            info?["CFBundleName"] as? String,
            info?["CFBundleDisplayName"] as? String,
        ].compactMap { $0 }
    }

    /// Read from disk each time; `Bundle` caches what it read first.
    private func info(of bundle: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }
}
