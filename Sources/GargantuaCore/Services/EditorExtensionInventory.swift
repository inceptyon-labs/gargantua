import Foundation

private struct RegistryIdentifier: Decodable { let id: String }
private struct RegistryLocation: Decodable { let path: String? }
private struct RegistryMetadata: Decodable { let installedTimestamp: Int64? }
private struct RegistryEntry: Decodable {
    let identifier: RegistryIdentifier
    let version: String?
    let location: RegistryLocation?
    let relativeLocation: String?
    let metadata: RegistryMetadata?
}

private struct RegistryAccumulator {
    var folderNames = Set<String>()
    var ids: [String: Int64?] = [:]
    var versions: [String: String] = [:]
    private var newest: [String: Int64] = [:]
    private var unstamped = Set<String>()

    /// Returns false when the entry names no folder, so the registry can't be trusted.
    mutating func add(_ entry: RegistryEntry) -> Bool {
        guard let name = entry.relativeLocation ?? entry.location?.path.map({ ($0 as NSString).lastPathComponent }) else {
            return false
        }
        folderNames.insert(name.lowercased())
        let id = entry.identifier.id.lowercased()
        if let stamp = entry.metadata?.installedTimestamp {
            guard stamp >= newest[id] ?? Int64.min else { return true }
            newest[id] = stamp
            if !unstamped.contains(id) { ids[id] = stamp }
            if let version = entry.version { versions[id] = version }
        } else {
            unstamped.insert(id)
            ids[id] = .some(nil)
            if newest[id] == nil, let version = entry.version { versions[id] = version }
        }
        return true
    }
}

/// Reads a VS Code-family editor's extension registries and extension folders.
/// Returns nil whenever a registry can't be trusted, so callers never treat
/// a registered extension as orphaned.
public struct EditorExtensionInventory: Sendable {
    public init() {}

    public func snapshot(for editor: EditorDefinition) -> EditorExtensionSnapshot? {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: editor.extensionsDirectory.path, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }

        var registryURLs = [editor.extensionsDirectory.appendingPathComponent("extensions.json")]
        let profilesDir = editor.userDataDirectory.appendingPathComponent("User/profiles", isDirectory: true)
        var profiles: [URL] = []
        do {
            profiles = try fm.contentsOfDirectory(at: profilesDir, includingPropertiesForKeys: nil)
        } catch {
            guard Self.isMissingPath(error) else { return nil }
        }
        for profile in profiles.sorted(by: { $0.path < $1.path }) {
            let registry = profile.appendingPathComponent("extensions.json")
            if fm.fileExists(atPath: registry.path) { registryURLs.append(registry) }
        }

        var acc = RegistryAccumulator()
        var modified: Date?
        for url in registryURLs {
            guard let data = try? Data(contentsOf: url),
                  let entries = try? JSONDecoder().decode([RegistryEntry].self, from: data) else { return nil }
            if let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
                modified = max(modified ?? date, date)
            }
            for entry in entries where !acc.add(entry) { return nil }
        }

        return EditorExtensionSnapshot(
            editor: editor,
            registeredFolderNames: acc.folderNames,
            registeredIDs: acc.ids,
            registeredVersions: acc.versions,
            obsoleteFolderNames: obsoleteFolders(in: editor.extensionsDirectory),
            registryCount: registryURLs.count,
            registryModifiedAt: modified,
            folders: scanFolders(in: editor.extensionsDirectory.resolvingSymlinksInPath())
        )
    }

    /// True only for "no such file or directory" / "not a directory" errors.
    private static func isMissingPath(_ error: Error) -> Bool {
        let ns = error as NSError
        if let cocoa = error as? CocoaError, cocoa.code == .fileReadNoSuchFile || cocoa.code == .fileNoSuchFile { return true }
        let candidates = [ns] + [ns.userInfo[NSUnderlyingErrorKey] as? NSError].compactMap { $0 }
        return candidates.contains { $0.domain == NSPOSIXErrorDomain && [ENOENT, ENOTDIR].contains(Int32($0.code)) }
    }

    private func obsoleteFolders(in dir: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(".obsolete")),
              let map = try? JSONDecoder().decode([String: Bool].self, from: data) else { return [] }
        return Set(map.filter { $0.value }.keys.map { $0.lowercased() })
    }

    private func scanFolders(in dir: URL) -> [EditorExtensionFolder] {
        let children = (try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return children
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            .map(folder(at:))
            .sorted { $0.folderName < $1.folderName }
    }

    private func folder(at url: URL) -> EditorExtensionFolder {
        let name = url.lastPathComponent
        let package = Self.readJSON(url.appendingPathComponent("package.json"))

        // Version suffix starts at the first "-" followed by a digit.
        var stem = name
        var suffixVersion = ""
        if let range = name.range(of: #"-(?=[0-9])"#, options: .regularExpression) {
            stem = String(name[..<range.lowerBound])
            suffixVersion = String(name[range.upperBound...].split(separator: "-", omittingEmptySubsequences: false)[0])
        }

        var extensionID = stem.lowercased()
        if let publisher = package?["publisher"] as? String, let pkgName = package?["name"] as? String {
            extensionID = "\(publisher).\(pkgName)".lowercased()
        }
        let version = (package?["version"] as? String) ?? suffixVersion

        var display = package?["displayName"] as? String
        if let value = display, value.count > 2, value.hasPrefix("%"), value.hasSuffix("%") {
            let nls = Self.readJSON(url.appendingPathComponent("package.nls.json"))
            display = nls?[String(value.dropFirst().dropLast())] as? String
        }
        return EditorExtensionFolder(
            folderName: name,
            url: url,
            extensionID: extensionID,
            version: version,
            displayName: display ?? (package?["name"] as? String) ?? name
        )
    }

    private static func readJSON(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
