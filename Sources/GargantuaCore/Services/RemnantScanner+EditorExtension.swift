import Foundation

extension RemnantScanner {
    static let extensionRuleTag = "extension_pack"
    static let sharedDataGuardTag = "shared_data_guard"

    static func isExtensionRule(_ rule: RemnantRule) -> Bool {
        rule.tags.contains(extensionRuleTag) || !(rule.appliesTo?.extensionIDs.isEmpty ?? true)
    }

    /// Extension rules naming specific ids behave like app packs: they run first and reserve their paths.
    static func isScopedExtensionRule(_ rule: RemnantRule) -> Bool {
        !(rule.appliesTo?.extensionIDs.isEmpty ?? true)
    }

    /// Whether `rule` may run for `app`: apps never use extension rules; extension items use only them.
    static func ruleApplies(_ rule: RemnantRule, to app: AppInfo) -> Bool {
        guard let reference = app.editorExtension else {
            return !isExtensionRule(rule) && (rule.appliesTo?.matches(bundleID: app.bundleID) ?? true)
        }
        guard isExtensionRule(rule) else { return false }
        let ids = rule.appliesTo?.extensionIDs ?? []
        return ids.isEmpty || ids.contains(reference.extensionID)
    }

    /// Holds back data outside the editor's own folders when another install or sibling extension may still use it.
    static func applySharedDataGuard(
        to items: [RemnantItem],
        rule: RemnantRule,
        reference: EditorExtensionReference
    ) -> [RemnantItem] {
        let siblings = Set((rule.appliesTo?.extensionIDs ?? []).filter { $0 != reference.extensionID })
        let usedElsewhere = reference.sharedWithOtherInstalls
            || !siblings.isDisjoint(with: reference.otherRegisteredExtensionIDs)
        let roots = [reference.userDataDirectory, reference.extensionsDirectory] + reference.additionalUserDataDirectories
        return items.map { item in
            let outside = !roots.contains(where: { isPath(item.path, under: $0) })
            let incomplete = outside && !reference.inventoryComplete
            guard outside, usedElsewhere || incomplete else { return item }
            let note = usedElsewhere
                ? " Kept: another installed extension or editor still uses this data."
                : " Kept: Gargantua couldn't read every editor's extension list, so another editor may still use this data."
            return RemnantItem(
                id: item.id,
                appBundleID: item.appBundleID,
                category: item.category,
                path: item.path,
                size: item.size,
                safety: .protected_,
                confidence: item.confidence,
                explanation: item.explanation + note,
                source: item.source,
                ruleID: item.ruleID,
                lastAccessed: item.lastAccessed,
                regenerates: item.regenerates,
                tags: unique(item.tags + [sharedDataGuardTag]),
                scanTimeResolvedParent: item.scanTimeResolvedParent
            )
        }
    }

    private static func isPath(_ path: String, under root: String) -> Bool {
        let candidates = [path, URL(fileURLWithPath: path).resolvingSymlinksInPath().path]
        let roots = [root, URL(fileURLWithPath: root).resolvingSymlinksInPath().path]
        return candidates.contains { candidate in
            roots.contains { candidate == $0 || candidate.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }
        }
    }
}
