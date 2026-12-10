import Foundation

/// Lists VS Code-family editor extensions as Smart Uninstaller items.
public struct EditorExtensionCatalog: Sendable {
    private let editors: [EditorDefinition]
    private let inventory: EditorExtensionInventory
    private let appLocator: @Sendable (EditorDefinition) -> URL?

    public init(
        editors: [EditorDefinition] = EditorDefinition.defaults(homeDirectory: FileManager.default.homeDirectoryForCurrentUser),
        inventory: EditorExtensionInventory = EditorExtensionInventory(),
        appLocator: @escaping @Sendable (EditorDefinition) -> URL? = EditorExtensionCatalog.defaultAppLocator
    ) {
        self.editors = editors
        self.inventory = inventory
        self.appLocator = appLocator
    }

    /// First existing `/Applications/<name>` or `~/Applications/<name>` from `appBundleNames`.
    public static let defaultAppLocator: @Sendable (EditorDefinition) -> URL? = { editor in
        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots = [URL(fileURLWithPath: "/Applications", isDirectory: true),
                     home.appendingPathComponent("Applications", isDirectory: true),
        ]
        for name in editor.appBundleNames {
            for root in roots {
                let url = root.appendingPathComponent(name, isDirectory: true)
                if FileManager.default.fileExists(atPath: url.path) { return url }
            }
        }
        return nil
    }

    /// One AppInfo per registered extension per editor group.
    public func installedExtensions() -> [AppInfo] {
        let groups = loadGroups()
        var result: [AppInfo] = []
        for (index, group) in groups.enumerated() {
            let snapshot = group.snapshot
            for id in snapshot.registeredIDs.keys.sorted() {
                guard let folder = Self.bestFolder(for: id, in: snapshot) else { continue }
                let others = groups.enumerated().filter { $0.offset != index }
                let reference = makeReference(
                    id: id,
                    group: group,
                    version: folder.version,
                    shared: others.contains { $0.element.snapshot.registeredIDs[id] != nil },
                    allGroups: groups
                )
                result.append(AppInfo(
                    bundleID: "editor-extension:\(reference.editorID):\(id)",
                    name: folder.displayName,
                    shortVersion: folder.version,
                    bundlePath: folder.url.path,
                    lastUsedDate: Self.accessDate(of: folder.url),
                    isRunning: false,
                    isSystemApp: false,
                    sizeOnDisk: DirectorySizeScanner.directorySize(at: folder.url.path).totalSize,
                    editorExtension: reference
                ))
            }
        }
        return result
    }

    /// Ids not registered anywhere that still have globalStorage data or are named by a rule pack.
    public func remnantsOnlyCandidates(packExtensionIDs: Set<String>) -> [AppInfo] {
        let groups = loadGroups()
        let registered = Set(groups.flatMap { $0.snapshot.registeredIDs.keys })
        var owner: [String: Group] = [:]
        var ordered: [String] = []
        func note(_ id: String, _ group: Group) {
            guard !registered.contains(id), owner[id] == nil else { return }
            owner[id] = group
            ordered.append(id)
        }
        for group in groups {
            for editor in group.editors {
                for id in Self.globalStorageIDs(of: editor) { note(id, group) }
            }
        }
        let fallback = groups.first { group in
            group.editors.contains { Self.isDirectory($0.userDataDirectory) }
        }
        for id in packExtensionIDs.map({ $0.lowercased() }).sorted() {
            if let fallback { note(id, fallback) }
        }
        return ordered.compactMap { id in
            guard let group = owner[id] else { return nil }
            let reference = makeReference(id: id, group: group, version: nil, shared: false, allGroups: groups)
            return AppInfo(
                bundleID: "editor-extension:\(reference.editorID):\(id)",
                name: id,
                bundlePath: "",
                editorExtension: reference
            )
        }
    }
}

private struct Group {
    let editors: [EditorDefinition]
    let snapshot: EditorExtensionSnapshot
}

private extension EditorExtensionCatalog {
    func loadGroups() -> [Group] {
        var order: [String] = []
        var members: [String: [(EditorDefinition, EditorExtensionSnapshot?)]] = [:]
        for editor in editors {
            let key = editor.extensionsDirectory.resolvingSymlinksInPath().path
            if members[key] == nil { order.append(key) }
            members[key, default: []].append((editor, inventory.snapshot(for: editor)))
        }
        return order.compactMap { key in
            let list = members[key] ?? []
            let snapshots = list.compactMap(\.1)
            guard snapshots.count == list.count,
                  let snapshot = list.count == 1 ? snapshots.first : EditorExtensionSnapshot.merged(snapshots)
            else { return nil }
            return Group(editors: list.map(\.0), snapshot: snapshot)
        }
    }

    static func bestFolder(for id: String, in snapshot: EditorExtensionSnapshot) -> EditorExtensionFolder? {
        snapshot.folders
            .filter { snapshot.registeredFolderNames.contains($0.folderName.lowercased()) && $0.extensionID == id }
            .max { StaleVersionIdentifier($0.version) < StaleVersionIdentifier($1.version) }
    }

    func makeReference(
        id: String,
        group: Group,
        version: String?,
        shared: Bool,
        allGroups: [Group]
    ) -> EditorExtensionReference {
        let first = group.editors[0]
        let appURL = group.editors.lazy.compactMap { appLocator($0) }.first
        var others = Set<String>()
        for other in allGroups { others.formUnion(other.snapshot.registeredIDs.keys) }
        others.remove(id)
        var profiles: [String] = []
        for editor in group.editors {
            for name in Self.profileNames(for: id, editor: editor) where !profiles.contains(name) { profiles.append(name) }
        }
        let cli = first.cliName.isEmpty ? nil : first.cliName
        return EditorExtensionReference(
            editorID: first.id,
            editorName: first.displayName,
            extensionID: id,
            publisher: id.split(separator: ".", maxSplits: 1).first.map(String.init) ?? id,
            version: version,
            userDataDirectory: first.userDataDirectory.path,
            extensionsDirectory: first.extensionsDirectory.path,
            editorAppPath: appURL?.path,
            cliName: cli,
            profileNames: profiles,
            sharedWithOtherInstalls: shared,
            otherRegisteredExtensionIDs: others
        )
    }

    static func profileNames(for id: String, editor: EditorDefinition) -> [String] {
        let user = editor.userDataDirectory.appendingPathComponent("User", isDirectory: true)
        guard let data = try? Data(contentsOf: user.appendingPathComponent("globalStorage/storage.json")),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let profiles = root["userDataProfiles"] as? [[String: Any]] else { return [] }
        var names: [String] = []
        for profile in profiles {
            guard let location = profile["location"] as? String, let name = profile["name"] as? String,
                  !location.contains("/"), location != "..", !location.isEmpty else { continue }
            let registry = user.appendingPathComponent("profiles/\(location)/extensions.json")
            guard let bytes = try? Data(contentsOf: registry),
                  let entries = (try? JSONSerialization.jsonObject(with: bytes)) as? [[String: Any]] else { continue }
            let listed = entries.contains {
                (($0["identifier"] as? [String: Any])?["id"] as? String)?.lowercased() == id
            }
            if listed, !names.contains(name) { names.append(name) }
        }
        return names
    }

    static func globalStorageIDs(of editor: EditorDefinition) -> [String] {
        let dir = editor.userDataDirectory.appendingPathComponent("User/globalStorage", isDirectory: true)
        let children = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.isDirectoryKey]
        )) ?? []
        return children
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            .map { $0.lastPathComponent.lowercased() }
            .filter { $0.contains(".") && !$0.hasPrefix(".") }
            .sorted()
    }

    static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    static func accessDate(of url: URL) -> Date? {
        let values = try? url.resourceValues(forKeys: [.contentAccessDateKey, .contentModificationDateKey])
        return values?.contentAccessDate ?? values?.contentModificationDate
    }
}
