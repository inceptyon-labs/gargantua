import Foundation

extension StaleVersionScanAdapter {
    private struct IDEFolder {
        let url: URL
        let product: String
        let version: String
    }

    private static let ideDisplayNames: [String: String] = [
        "IdeaIC": "IntelliJ IDEA Community",
        "IntelliJIdea": "IntelliJ IDEA",
        "IdeaIE": "IntelliJ IDEA Educational",
        "PyCharmCE": "PyCharm Community",
        "AndroidStudio": "Android Studio",
        "AndroidStudioPreview": "Android Studio Preview",
    ]

    /// Splits `IdeaIC2022.3` into `("IdeaIC", "2022.3")`; nil for any other name.
    private static func splitIDEFolderName(_ name: String) -> (product: String, version: String)? {
        guard let match = name.wholeMatch(of: /([A-Za-z]+)([0-9]{4}(?:\.[0-9]+)+)/) else { return nil }
        return (String(match.1), String(match.2))
    }

    private static func prettyIDEName(_ product: String) -> String {
        ideDisplayNames[product] ?? product
    }

    /// Unified IntelliJ IDEA and PyCharm replaced their Community product names (`IdeaIC`, `PyCharmCE`).
    private static func lineage(_ product: String) -> String {
        switch product {
        case "IdeaIC": "IntelliJIdea"
        case "PyCharmCE": "PyCharm"
        default: product
        }
    }

    private static let recentUseWindow: TimeInterval = 30 * 24 * 60 * 60

    /// Latest change to the folder or its `options` subfolder; nil when neither can be read.
    private static func lastUsed(_ url: URL) -> Date? {
        let modified = { (url: URL) in try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        return [modified(url), modified(url.appendingPathComponent("options", isDirectory: true))]
            .compactMap(\.self)
            .max()
    }

    func discoverVersionedProductFolderGroups(
        family: StaleVersionFamilyDefinition,
        productPrefix: String?,
        installedDataDirectories: () -> Set<String>
    ) -> [StaleVersionGroup] {
        let folders = family.roots.flatMap { root in
            versionDirectories(in: root).compactMap { url -> IDEFolder? in
                guard let parts = Self.splitIDEFolderName(url.lastPathComponent) else { return nil }
                if let productPrefix, !parts.product.hasPrefix(productPrefix) { return nil }
                return IDEFolder(url: url, product: parts.product, version: parts.version)
            }
        }
        guard !folders.isEmpty else { return [] }

        let installedNames = installedDataDirectories()
        return Dictionary(grouping: folders, by: { Self.lineage($0.product) })
            .sorted { $0.key < $1.key }
            .compactMap { lineage, lineageFolders in
                ideSettingsGroup(
                    family: family,
                    lineage: lineage,
                    folders: lineageFolders,
                    installedNames: installedNames
                )
            }
    }

    private func ideSettingsGroup(
        family: StaleVersionFamilyDefinition,
        lineage: String,
        folders: [IDEFolder],
        installedNames: Set<String>
    ) -> StaleVersionGroup? {
        let groupPretty = Self.prettyIDEName(lineage)
        let familyID = "\(family.id)-\(lineage.lowercased())"
        let candidates = folders.compactMap { folder -> (IDEFolder, StaleVersionCandidate)? in
            makeCandidate(
                family: family,
                familyID: familyID,
                productName: Self.prettyIDEName(folder.product),
                versionName: folder.version,
                url: folder.url
            ).map { (folder, $0) }
        }
        guard !candidates.isEmpty else { return nil }

        let installedVersions = installedNames
            .compactMap { Self.splitIDEFolderName($0) }
            .filter { Self.lineage($0.product) == lineage }
            .map(\.version)
            .sorted { StaleVersionIdentifier($0) < StaleVersionIdentifier($1) }
        let isInstalled = !installedVersions.isEmpty
        let ordered = candidates.sorted { lhs, rhs in
            if lhs.1.version != rhs.1.version { return lhs.1.version > rhs.1.version }
            return lhs.1.path.localizedStandardCompare(rhs.1.path) == .orderedAscending
        }

        let newest = isInstalled
            ? Set(Array(Set(ordered.map(\.1.version))).sorted(by: >).prefix(policy.keepLatest(for: family)))
            : []
        let keptNewestVersion = ordered.first { newest.contains($0.1.version) }?.0.version ?? ""
        let recentlyUsedNewest: StaleVersionIdentifier? = {
            guard !isInstalled, let top = ordered.first?.1.version else { return nil }
            let usedRecently = ordered.contains { folder, candidate in
                guard candidate.version == top, let used = Self.lastUsed(folder.url) else { return false }
                return Date().timeIntervalSince(used) < Self.recentUseWindow
            }
            return usedRecently ? top : nil
        }()
        let installedText = installedVersions.count == 1
            ? "\(groupPretty) \(installedVersions[0]) is installed"
            : "\(groupPretty) \(installedVersions.joined(separator: ", ")) are installed"

        let decisions = ordered.map { folder, candidate -> StaleVersionDecision in
            let version = folder.version
            let pretty = Self.prettyIDEName(folder.product)
            func decision(_ action: StaleVersionRetentionAction, _ rationale: String) -> StaleVersionDecision {
                StaleVersionDecision(candidate: candidate, action: action, rationale: rationale)
            }
            if policy.isPinned(path: candidate.path) {
                return decision(.keep, "\(pretty) \(version) settings are pinned by a user exclusion.")
            }
            if installedNames.contains(folder.url.lastPathComponent) {
                return decision(.keep, "\(pretty) \(version) is installed and uses this settings folder.")
            }
            if newest.contains(candidate.version) {
                return decision(
                    .keep,
                    "\(pretty) \(version) is the newest settings folder; a newer version imports it on first launch."
                )
            }
            if recentlyUsedNewest == candidate.version {
                return decision(.keep, "\(pretty) \(version) settings changed in the last 30 days, "
                    + "so the IDE may still be installed somewhere Gargantua doesn't look.")
            }
            if isInstalled {
                return decision(.drop, "\(installedText) and the newer \(keptNewestVersion) settings folder is kept, "
                    + "so this \(version) folder of older settings and plugins isn't needed.")
            }
            return decision(.drop, "No \(pretty) app is installed; this folder holds its \(version) settings and plugins. "
                + "Copy anything you want to keep from its options folder first.")
        }

        return StaleVersionGroup(familyID: familyID, productName: groupPretty, decisions: decisions)
    }
}
