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
    func carryingOver(_ earlier: [RemnantItem]) -> UninstallPlan {
        let known = Set(remnants.map(\.path))
        let missed = earlier.filter { !known.contains($0.path) && $0.category != .spotlightRules && Self.isPresent($0) }
        return UninstallPlan(
            id: id, app: app, appBundle: appBundle,
            remnants: remnants + missed.map(Self.renumbered),
            createdAt: createdAt
        )
    }

    /// Spotlight rules are preference entries, not files, so they always count as present.
    /// Doesn't follow symlinks: a link to the removed app is itself a leftover.
    private static func isPresent(_ item: RemnantItem) -> Bool {
        item.category == .spotlightRules || (try? FileManager.default.attributesOfItem(atPath: item.path)) != nil
    }

    /// Scan IDs count up per scan, so an ID from another scan can already belong
    /// to a different file here, and selecting one would select both.
    private static func renumbered(_ item: RemnantItem) -> RemnantItem {
        RemnantItem(
            id: "earlier-scan-\(item.id)",
            appBundleID: item.appBundleID,
            category: item.category,
            path: item.path,
            size: item.size,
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
