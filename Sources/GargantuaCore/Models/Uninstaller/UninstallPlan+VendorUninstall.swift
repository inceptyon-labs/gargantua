import Foundation

extension UninstallPlan {
    /// Drops items the vendor's uninstaller already removed.
    func droppingMissingItems() -> UninstallPlan {
        UninstallPlan(
            id: id, app: app,
            appBundle: appBundle.flatMap { Self.isPresent($0) ? $0 : nil },
            remnants: remnants.filter(Self.isPresent),
            createdAt: createdAt
        )
    }

    /// Adds what an earlier scan found, is still on disk, and this scan missed.
    /// The vendor's uninstaller may have erased the install receipts that led to it.
    /// Measures each item again: it may have emptied a folder and left the folder.
    func carryingOver(_ earlier: [RemnantItem]) -> UninstallPlan {
        let known = Set(remnants.map(\.path))
        let missed = earlier.compactMap { item -> RemnantItem? in
            guard !known.contains(item.path), item.category != .spotlightRules, Self.isPresent(item),
                  // A scan leaves out empty items too.
                  let size = RemnantScanner.metadata(at: item.path)?.size, size > 0
            else { return nil }
            return Self.renumbered(item, size: size)
        }
        return UninstallPlan(
            id: id, app: app, appBundle: appBundle,
            remnants: remnants + missed,
            createdAt: createdAt
        )
    }

    /// Spotlight rules are preference entries, not files, so they always count as present.
    /// A link to the removed app is itself a leftover, so links aren't followed, except
    /// where only the root helper can delete: it refuses links.
    private static func isPresent(_ item: RemnantItem) -> Bool {
        if item.category == .spotlightRules { return true }
        return UninstallExecutor.needsPrivilegedHelper(category: item.category.rawValue, path: item.path)
            ? FileManager.default.fileExists(atPath: item.path)
            : CleanupEngine.entryExists(atPath: item.path)
    }

    /// Scan IDs count up per scan, so an ID from another scan can already belong
    /// to a different file here, and selecting one would select both.
    private static func renumbered(_ item: RemnantItem, size: Int64) -> RemnantItem {
        RemnantItem(
            id: "earlier-scan-\(item.id)",
            appBundleID: item.appBundleID,
            category: item.category,
            path: item.path,
            size: size,
            safety: item.safety,
            confidence: item.confidence,
            explanation: item.explanation,
            source: item.source,
            ruleID: item.ruleID,
            lastAccessed: item.lastAccessed,
            regenerates: item.regenerates,
            tags: item.tags,
            scanTimeResolvedParent: item.scanTimeResolvedParent
        )
    }
}
