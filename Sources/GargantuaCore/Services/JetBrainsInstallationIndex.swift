import Foundation

/// Finds which JetBrains-platform IDE versions are installed, by the settings folder each one uses.
public enum JetBrainsInstallationIndex {
    private struct ProductInfo: Decodable {
        let dataDirectoryName: String?
    }

    /// `dataDirectoryName` from each bundle's Contents/Resources/product-info.json; bundles without a readable one are skipped.
    public static func installedDataDirectoryNames(bundles: [URL]) -> Set<String> {
        var names = Set<String>()
        for bundle in bundles {
            let url = bundle.appendingPathComponent("Contents/Resources/product-info.json")
            guard let data = try? Data(contentsOf: url),
                  let info = try? JSONDecoder().decode(ProductInfo.self, from: data),
                  let name = info.dataDirectoryName, !name.isEmpty
            else { continue }
            names.insert(name)
        }
        return names
    }

    /// `.app` bundles in a legacy Toolbox tree: <appsRoot>/<product>/<channel>/<build>/<Name>.app
    public static func toolboxBundles(appsRoot: URL) -> [URL] {
        let fm = FileManager.default
        func children(_ url: URL) -> [URL] {
            (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        }
        return children(appsRoot).flatMap { product in
            children(product).flatMap { channel in
                children(channel).flatMap { build in
                    children(build).filter { $0.pathExtension == "app" }
                }
            }
        }
    }

    /// Default: DefaultAppBundleEnumerator().enumerateBundles() + toolboxBundles(~/Library/Application Support/JetBrains/Toolbox/apps)
    public static func installedDataDirectoryNames() -> Set<String> {
        let toolboxRoot = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/JetBrains/Toolbox/apps", isDirectory: true)
        return installedDataDirectoryNames(
            bundles: DefaultAppBundleEnumerator().enumerateBundles() + toolboxBundles(appsRoot: toolboxRoot)
        )
    }
}
