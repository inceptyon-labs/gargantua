import Foundation

/// Reduces a package receipt's file list to the rows worth showing for one app.
///
/// A receipt lists every file and folder its installer touched: tens of
/// thousands of entries, including the app bundle's own contents and shared
/// folders such as `/Library/Application Support`. The selector keeps one row
/// per bundle or fully-owned folder, loose files otherwise, and never a folder
/// that holds anything the receipt doesn't list.
struct ReceiptRowSelector {
    /// Folders macOS treats as one item. An app update adds files a receipt
    /// doesn't know about, so these aren't checked file by file.
    static let bundleExtensions: Set<String> = [
        "app", "appex", "bundle", "component", "dext", "driver", "framework", "kext",
        "plugin", "prefpane", "qlgenerator", "systemextension", "vst", "vst3", "xpc",
    ]

    /// macOS keeps the layout of a freshly installed data volume here. Folders
    /// in it are the system's, whatever a receipt says.
    private static let systemLayoutRoot = "/System/Library/Templates/Data"

    let fileManager: FileManager
    let isProtectedRoot: (String) -> Bool

    /// - Parameter claimed: paths a remnant rule already emitted. Neither they,
    ///   nor anything inside them, nor any folder around them becomes a row, so
    ///   a rule's classification can't be bypassed through its parent folder.
    func rows(
        from candidates: [PackageReceiptCandidate],
        for app: AppInfo,
        claimed: Set<String>
    ) -> [PackageReceiptCandidate] {
        let bundlePath = Self.key(app.bundlePath)
        var listed: Set<String> = []
        var present: [PackageReceiptCandidate] = []
        var sharedPackages: Set<String> = []

        for candidate in candidates {
            let key = Self.key(candidate.path)
            guard key != bundlePath, !key.hasPrefix(bundlePath + "/") else { continue }
            guard fileManager.fileExists(atPath: candidate.path) else { continue }
            if Self.isInsideApp(candidate.path) {
                sharedPackages.insert(candidate.pkgID)
                continue
            }
            if listed.insert(key).inserted { present.append(candidate) }
        }

        let claimedKeys = Set(claimed.map(Self.key))
        var taken = claimedKeys
        var rows: [PackageReceiptCandidate] = []
        // Parents before children, so a chosen folder covers what's in it.
        let ordered = present.enumerated().sorted {
            (Self.depth($0.element.path), $0.offset) < (Self.depth($1.element.path), $1.offset)
        }
        for (_, candidate) in ordered {
            // The installer also put down another app that is still here, so
            // its support files may be that app's.
            if sharedPackages.contains(candidate.pkgID) { continue }
            let key = Self.key(candidate.path)
            if Self.isCovered(key, by: taken) || isProtectedRoot(candidate.path) { continue }
            if isFolder(candidate.path) {
                guard !claimedKeys.contains(where: { $0.hasPrefix(key + "/") }),
                      isBundle(candidate.path) || isWhollyListed(candidate.path, listed: listed)
                else { continue }
            }
            taken.insert(key)
            rows.append(candidate)
        }
        return rows
    }

    // MARK: - Internal

    /// Volumes are case-insensitive by default, and receipts don't always
    /// match the case on disk.
    private static func key(_ path: String) -> String { path.lowercased() }

    private static func depth(_ path: String) -> Int { path.utf8.count { $0 == UInt8(ascii: "/") } }

    /// Whether `path` is, or is inside, an app in an Applications folder.
    /// Helper apps in support folders don't count: they belong to the package.
    private static func isInsideApp(_ path: String) -> Bool {
        guard let folder = path.range(of: "/Applications/"),
              let suffix = path.range(of: ".app", range: folder.upperBound ..< path.endIndex),
              suffix.upperBound == path.endIndex || path[suffix.upperBound] == "/"
        else { return false }
        return true
    }

    private static func isCovered(_ key: String, by taken: Set<String>) -> Bool {
        var current = key
        while current.count > 1 {
            if taken.contains(current) { return true }
            current = (current as NSString).deletingLastPathComponent
        }
        return false
    }

    /// Whether `path` is a real folder. A link to one is a single item.
    private func isFolder(_ path: String) -> Bool {
        (try? fileManager.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeDirectory
    }

    private func isBundle(_ path: String) -> Bool {
        Self.bundleExtensions.contains((path as NSString).pathExtension.lowercased())
    }

    private func isWhollyListed(_ folder: String, listed: Set<String>) -> Bool {
        !isSystemFolder(folder) && containsOnlyListed(folder, listed: listed)
    }

    private func isSystemFolder(_ path: String) -> Bool {
        // `/usr/local/bin`, `/usr/local/lib` and so on are shared by convention,
        // but a new Mac doesn't have them, so the layout doesn't either.
        (path as NSString).deletingLastPathComponent == "/usr/local"
            || fileManager.fileExists(atPath: Self.systemLayoutRoot + path)
    }

    private func containsOnlyListed(_ folder: String, listed: Set<String>) -> Bool {
        guard let names = try? fileManager.contentsOfDirectory(atPath: folder) else { return false }
        return names.allSatisfy { name in
            if name == ".DS_Store" { return true }
            let child = folder + "/" + name
            guard listed.contains(Self.key(child)) else { return false }
            return !isFolder(child) || containsOnlyListed(child, listed: listed)
        }
    }
}
