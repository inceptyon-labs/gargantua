import Foundation

/// What the Smart Uninstaller needs from an editor extension catalog.
public protocol EditorExtensionCataloging: Sendable {
    func installedExtensions() -> [AppInfo]
    func remnantsOnlyCandidates() -> [AppInfo]
    /// Re-reads the registries and rebuilds `app`'s reference without sizing folders.
    /// nil when the extension is gone from that editor (and has no leftovers), or a
    /// leftovers-only row became registered again; the user should rescan then.
    func refreshed(_ app: AppInfo) -> AppInfo?
}

/// Lists VS Code-family editor extensions as Smart Uninstaller items.
public struct EditorExtensionCatalog: EditorExtensionCataloging {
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
        let (groups, complete) = loadGroups()
        var result: [AppInfo] = []
        for index in groups.indices {
            for id in groups[index].snapshot.registeredIDs.keys.sorted() {
                if let item = installedItem(id: id, index: index, groups: groups, complete: complete, size: nil) {
                    result.append(item)
                }
            }
        }
        return result
    }

    public func refreshed(_ app: AppInfo) -> AppInfo? {
        guard let reference = app.editorExtension else { return app }
        let id = reference.extensionID
        let (groups, complete) = loadGroups()
        let index = groups.indices.first {
            groups[$0].editors[0].id == reference.editorID && groups[$0].snapshot.registeredIDs[id] != nil
        }
        if let index {
            // Registered now: a live extension is refreshed in place, but never
            // switched to another editor, and a leftovers row needs a rescan.
            guard !app.isRemnantsOnly,
                  let item = installedItem(id: id, index: index, groups: groups, complete: complete, size: app.sizeOnDisk ?? 0),
                  item.bundleID == app.bundleID else { return nil }
            return item
        }
        guard app.isRemnantsOnly else { return nil }
        return remnantsOnlyCandidates().first { $0.bundleID == app.bundleID }
    }

    /// `size` nil measures the folder; pass a value to skip the directory walk.
    private func installedItem(id: String, index: Int, groups: [Group], complete: Bool, size: Int64?) -> AppInfo? {
        let group = groups[index]
        guard EditorExtensionReference.isValidExtensionID(id),
              let folder = Self.bestFolder(for: id, in: group.snapshot) else { return nil }
        let shared = groups.enumerated().contains { $0.offset != index && $0.element.snapshot.registeredIDs[id] != nil }
        let reference = makeReference(
            id: id, group: group, version: folder.version, shared: shared, allGroups: groups, inventoryComplete: complete
        )
        return AppInfo(
            bundleID: "editor-extension:\(reference.editorID):\(id)",
            name: folder.displayName,
            shortVersion: folder.version,
            bundlePath: folder.url.path,
            lastUsedDate: Self.accessDate(of: folder.url),
            isRunning: false,
            isSystemApp: false,
            sizeOnDisk: size ?? DirectorySizeScanner.directorySize(at: folder.url.path).totalSize,
            editorExtension: reference
        )
    }

    /// Ids not registered anywhere and not built into the editor app that still have
    /// id-specific data: a globalStorage folder or a cached VSIX. Groups whose editor
    /// app can't be located are skipped, since their built-in extensions are unknown.
    public func remnantsOnlyCandidates() -> [AppInfo] {
        let (groups, complete) = loadGroups()
        guard complete else { return [] }
        var registered = Set(groups.flatMap { $0.snapshot.registeredIDs.keys })
        var eligible: [Group] = []
        for group in groups {
            let apps = group.editors.map { appLocator($0) }
            guard apps.allSatisfy({ $0 != nil }) else { continue }
            for app in apps.compactMap({ $0 }) { registered.formUnion(Self.builtInIDs(appURL: app)) }
            eligible.append(group)
        }
        var owner: [String: Group] = [:]
        var ordered: [String] = []
        for group in eligible {
            for editor in group.editors {
                for id in Self.globalStorageIDs(of: editor) + Self.cachedVSIXIDs(of: editor) {
                    guard EditorExtensionReference.isValidExtensionID(id),
                          !registered.contains(id), owner[id] == nil else { continue }
                    owner[id] = group
                    ordered.append(id)
                }
            }
        }
        return ordered.compactMap { id in
            guard let group = owner[id] else { return nil }
            let reference = makeReference(
                id: id, group: group, version: nil, shared: false, allGroups: groups, inventoryComplete: complete
            )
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
    /// `complete` is false when an editor's extensions directory exists but its registries couldn't be read.
    func loadGroups() -> (groups: [Group], complete: Bool) {
        var order: [String] = []
        var members: [String: [(EditorDefinition, EditorExtensionSnapshot?)]] = [:]
        for editor in editors {
            let key = editor.extensionsDirectory.resolvingSymlinksInPath().path
            if members[key] == nil { order.append(key) }
            members[key, default: []].append((editor, inventory.snapshot(for: editor)))
        }
        var complete = true
        let groups: [Group] = order.compactMap { key in
            let list = members[key] ?? []
            let snapshots = list.compactMap(\.1)
            guard snapshots.count == list.count,
                  let snapshot = list.count == 1 ? snapshots.first : EditorExtensionSnapshot.merged(snapshots)
            else {
                if list.contains(where: { Self.isDirectory($0.0.extensionsDirectory) }) { complete = false }
                return nil
            }
            return Group(editors: list.map(\.0), snapshot: snapshot)
        }
        return (groups, complete)
    }

    static func bestFolder(for id: String, in snapshot: EditorExtensionSnapshot) -> EditorExtensionFolder? {
        snapshot.folders
            .filter { snapshot.registeredFolderNames.contains($0.folderName.lowercased()) && $0.extensionID == id }
            .max { StaleVersionIdentifier($0.version) < StaleVersionIdentifier($1.version) }
    }

    // swiftlint:disable:next function_parameter_count
    func makeReference(
        id: String,
        group: Group,
        version: String?,
        shared: Bool,
        allGroups: [Group],
        inventoryComplete: Bool
    ) -> EditorExtensionReference {
        let first = group.editors[0]
        let located = group.editors.lazy.compactMap { editor in appLocator(editor).map { (editor, $0) } }.first
        let appURL = located?.1
        let cliEditor = located?.0 ?? first
        var others = Set<String>()
        for other in allGroups { others.formUnion(other.snapshot.registeredIDs.keys) }
        others.remove(id)
        // Profiles and the default registry come from the editor whose CLI will run.
        let profiles = Self.profileNames(for: id, editor: cliEditor)
        let memberApps = group.editors.compactMap { appLocator($0)?.path }
        let primaryData = first.userDataDirectory.path
        var additionalData: [String] = []
        for editor in group.editors.dropFirst() {
            let path = editor.userDataDirectory.path
            if path != primaryData, !additionalData.contains(path) { additionalData.append(path) }
        }
        let cli = cliEditor.cliName.isEmpty ? nil : cliEditor.cliName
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
            otherRegisteredExtensionIDs: others,
            inventoryComplete: inventoryComplete,
            inDefaultProfile: Self.defaultRegistryIDs(of: cliEditor).contains(id),
            additionalUserDataDirectories: additionalData,
            memberAppPaths: memberApps
        )
    }

    /// Lowercased ids in the editor's top-level `extensions.json` (the default profile).
    static func defaultRegistryIDs(of editor: EditorDefinition) -> Set<String> {
        guard let data = try? Data(contentsOf: editor.extensionsDirectory.appendingPathComponent("extensions.json")),
              let entries = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        return Set(entries.compactMap { (($0["identifier"] as? [String: Any])?["id"] as? String)?.lowercased() })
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

    /// Ids of `<userData>/CachedExtensionVSIXs/<id>-<version>...` entries.
    static func cachedVSIXIDs(of editor: EditorDefinition) -> [String] {
        let dir = editor.userDataDirectory.appendingPathComponent("CachedExtensionVSIXs", isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var ids = Set<String>()
        for name in names.map({ $0.lowercased() }) where !name.hasPrefix(".") {
            // The id ends at the first "-" that is followed by a version like "1.2".
            let chars = Array(name)
            let cuts = chars.indices.filter { chars[$0] == "-" }
            guard let cut = cuts.first(where: { Self.startsWithVersion(String(chars[($0 + 1)...])) }) else { continue }
            let id = String(chars[..<cut])
            if id.contains("."), !id.hasPrefix(".") { ids.insert(id) }
        }
        return ids.sorted()
    }

    /// Lowercased `publisher.name` of each `<app>/Contents/Resources/app/extensions/*/package.json`.
    static func builtInIDs(appURL: URL) -> Set<String> {
        let dir = appURL.appendingPathComponent("Contents/Resources/app/extensions", isDirectory: true)
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var ids = Set<String>()
        for folder in folders {
            let manifest = dir.appendingPathComponent("\(folder)/package.json")
            guard let data = try? Data(contentsOf: manifest),
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let publisher = json["publisher"] as? String, let name = json["name"] as? String
            else { continue }
            ids.insert("\(publisher).\(name)".lowercased())
        }
        return ids
    }

    static func startsWithVersion(_ text: String) -> Bool {
        text.range(of: "^[0-9]+\\.[0-9]+", options: .regularExpression) != nil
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
