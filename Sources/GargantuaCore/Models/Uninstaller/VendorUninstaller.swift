import Foundation

/// An uninstaller app that an app's own developer ships with it.
public struct VendorUninstaller: Sendable, Equatable {
    /// The uninstaller's bundle, with Finder aliases and symlinks resolved.
    public let bundlePath: String
    /// The name the user sees in Finder: the alias's own name when there is one.
    public let name: String
    /// The developer named in the signing certificate.
    public let developerName: String

    public init(bundlePath: String, name: String, developerName: String) {
        self.bundlePath = bundlePath
        self.name = name
        self.developerName = developerName
    }
}

/// Pairs uninstallers with apps by name.
///
/// A shared developer isn't enough: every Adobe version and several Zoom
/// products share one, and each has its own uninstaller.
enum VendorUninstallerMatcher {
    static func isUninstallerName(_ name: String) -> Bool {
        name.range(of: "uninstall", options: .caseInsensitive) != nil
    }

    /// True when every word of the uninstaller's name, apart from "uninstall"
    /// or "uninstaller", is in one of the app's names. A bare "Uninstaller"
    /// names no app, so it matches nothing.
    static func matches(uninstallerName: String, appNames: [String]) -> Bool {
        let wanted = productWords(in: uninstallerName)
        guard !wanted.isEmpty else { return false }
        return appNames.contains { wanted.isSubset(of: words(in: $0)) }
    }

    /// True for "Uninstall Premiere 2026" when the app is Premiere 2027. False
    /// for names that don't say, such as "Uninstaller" or Adobe's "AMEBETA_27_2".
    static func namesOtherProduct(_ name: String, appNames: [String]) -> Bool {
        isUninstallerName(name) && !productWords(in: name).isEmpty && !matches(uninstallerName: name, appNames: appNames)
    }

    static func names(of app: AppInfo) -> [String] {
        [app.name, app.displayName, fileName(of: app.bundlePath)].compactMap { $0 }
    }

    /// The file name without its `.app`; other dots are part of the name, as in `zoom.us`.
    static func fileName(of path: String) -> String {
        let name = (path as NSString).lastPathComponent
        return name.lowercased().hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// Bundle IDs of uninstallers that sit next to the one listed app they
    /// belong to. One whose app is missing, or that could belong to several
    /// apps, isn't included.
    static func attachedUninstallerIDs(in apps: [AppInfo]) -> Set<String> {
        let uninstallers = apps.filter { isUninstallerName(fileName(of: $0.bundlePath)) }
        guard !uninstallers.isEmpty else { return [] }
        let uninstallerIDs = Set(uninstallers.map(\.bundleID))
        return Set(uninstallers.filter { uninstaller in
            let folder = (uninstaller.bundlePath as NSString).deletingLastPathComponent
            let parents = apps.filter { app in
                !uninstallerIDs.contains(app.bundleID)
                    && (app.bundlePath as NSString).deletingLastPathComponent == folder
                    && matches(uninstallerName: fileName(of: uninstaller.bundlePath), appNames: names(of: app))
            }
            return parents.count == 1
                && uninstaller.teamIdentifier != nil
                && parents[0].teamIdentifier == uninstaller.teamIdentifier
        }.map(\.bundleID))
    }

    private static func productWords(in uninstallerName: String) -> Set<String> {
        words(in: uninstallerName.replacingOccurrences(
            of: "uninstall(er)?", with: " ", options: [.regularExpression, .caseInsensitive]
        ))
    }

    private static func words(in name: String) -> Set<String> {
        Set(name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }
}
