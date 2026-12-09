import Foundation

extension StaleVersionScanAdapter {
    private struct IDEFolder {
        let url: URL
        let product: String
        let version: String
    }

    private static let ideDisplayNames: [String: String] = [
        "IdeaIC": "IntelliJ IDEA Community",
        "IntelliJIdea": "IntelliJ IDEA Ultimate",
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

    func discoverVersionedProductFolderGroups(
        family: StaleVersionFamilyDefinition,
        productPrefix: String?,
        installedDataDirectories: Set<String>
    ) -> [StaleVersionGroup] {
        let installedProducts = Set(installedDataDirectories.compactMap { Self.splitIDEFolderName($0)?.product })
        let folders = family.roots.flatMap { root in
            versionDirectories(in: root).compactMap { url -> IDEFolder? in
                guard let parts = Self.splitIDEFolderName(url.lastPathComponent) else { return nil }
                if let productPrefix, !parts.product.hasPrefix(productPrefix) { return nil }
                return IDEFolder(url: url, product: parts.product, version: parts.version)
            }
        }

        return Dictionary(grouping: folders, by: \.product).keys.sorted().compactMap { product in
            ideSettingsGroup(
                family: family,
                product: product,
                folders: folders.filter { $0.product == product },
                installedNames: installedDataDirectories,
                isInstalled: installedProducts.contains(product)
            )
        }
    }

    private func ideSettingsGroup(
        family: StaleVersionFamilyDefinition,
        product: String,
        folders: [IDEFolder],
        installedNames: Set<String>,
        isInstalled: Bool
    ) -> StaleVersionGroup? {
        let pretty = Self.prettyIDEName(product)
        let candidates = folders.compactMap { folder -> (IDEFolder, StaleVersionCandidate)? in
            makeCandidate(
                family: family,
                familyID: "\(family.id)-\(product.lowercased())",
                productName: pretty,
                versionName: folder.version,
                url: folder.url
            ).map { (folder, $0) }
        }
        guard !candidates.isEmpty else { return nil }

        let newest = isInstalled
            ? Set(candidates.map(\.1.version).sorted(by: >).prefix(policy.keepLatest(for: family)))
            : []
        let installedVersions = installedNames
            .compactMap { Self.splitIDEFolderName($0) }
            .filter { $0.product == product }
            .map(\.version)
            .sorted { StaleVersionIdentifier($0) < StaleVersionIdentifier($1) }
            .joined(separator: ", ")

        let decisions = candidates
            .sorted { $0.1.version > $1.1.version }
            .map { folder, candidate -> StaleVersionDecision in
                let version = folder.version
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
                if isInstalled {
                    return decision(.drop, "\(pretty) \(installedVersions) is installed; this \(version) folder holds settings and "
                        + "plugins from an older version, and the newer version already imported them.")
                }
                return decision(.drop, "No \(pretty) app is installed; this folder holds its \(version) settings and plugins. "
                    + "Copy anything you want to keep from its options folder first.")
            }

        return StaleVersionGroup(
            familyID: "\(family.id)-\(product.lowercased())",
            productName: pretty,
            decisions: decisions
        )
    }
}
