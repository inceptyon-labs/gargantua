import Foundation

/// A VS Code-family editor whose extensions live under a dot-directory in `$HOME`.
public struct EditorDefinition: Sendable, Equatable {
    public let id: String
    public let displayName: String
    public let extensionsDirectory: URL
    public let userDataDirectory: URL
    /// App bundle names (e.g. `Visual Studio Code.app`) used to detect the running editor from process executable paths.
    public let appBundleNames: [String]
    /// CLI binary name inside `<app>/Contents/Resources/app/bin` (e.g. `code`); empty when unknown.
    public let cliName: String

    public init(
        id: String,
        displayName: String,
        extensionsDirectory: URL,
        userDataDirectory: URL,
        appBundleNames: [String],
        cliName: String = ""
    ) {
        self.id = id
        self.displayName = displayName
        self.extensionsDirectory = extensionsDirectory
        self.userDataDirectory = userDataDirectory
        self.appBundleNames = appBundleNames
        self.cliName = cliName
    }

    public static func defaults(homeDirectory home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [EditorDefinition] {
        let support = home.appendingPathComponent("Library/Application Support", isDirectory: true)
        // swiftlint:disable:next function_parameter_count
        func editor(
            _ id: String, _ name: String, _ dot: String, _ data: String, _ apps: [String], _ cli: String
        ) -> EditorDefinition {
            EditorDefinition(
                id: id,
                displayName: name,
                extensionsDirectory: home.appendingPathComponent("\(dot)/extensions", isDirectory: true),
                userDataDirectory: support.appendingPathComponent(data, isDirectory: true),
                appBundleNames: apps,
                cliName: cli
            )
        }
        return [
            editor("vscode", "VS Code", ".vscode", "Code", ["Visual Studio Code.app"], "code"),
            editor(
                "vscode-insiders", "VS Code Insiders", ".vscode-insiders", "Code - Insiders",
                ["Visual Studio Code - Insiders.app"], "code-insiders"
            ),
            editor("vscodium", "VSCodium", ".vscode-oss", "VSCodium", ["VSCodium.app"], "codium"),
            editor("cursor", "Cursor", ".cursor", "Cursor", ["Cursor.app"], "cursor"),
            editor("windsurf", "Windsurf", ".windsurf", "Windsurf", ["Windsurf.app"], "windsurf"),
            editor("antigravity", "Antigravity", ".antigravity", "Antigravity", ["Antigravity.app"], "antigravity"),
            editor("antigravity-ide", "Antigravity IDE", ".antigravity-ide", "Antigravity IDE", ["Antigravity IDE.app"], "antigravity-ide"),
        ]
    }
}

/// An extension folder found on disk under an editor's extensions directory.
public struct EditorExtensionFolder: Sendable, Equatable {
    public let folderName: String
    public let url: URL
    /// Lowercased `publisher.name`.
    public let extensionID: String
    public let version: String
    public let displayName: String

    public init(folderName: String, url: URL, extensionID: String, version: String, displayName: String) {
        self.folderName = folderName
        self.url = url
        self.extensionID = extensionID
        self.version = version
        self.displayName = displayName
    }
}

/// What an editor's registries say is installed, alongside what is on disk.
public struct EditorExtensionSnapshot: Sendable, Equatable {
    public let editor: EditorDefinition
    /// Lowercased registered folder names (APFS is case-insensitive).
    public let registeredFolderNames: Set<String>
    /// Lowercased extension ID -> newest metadata.installedTimestamp (ms since epoch)
    /// among its registered entries; nil value when any entry for the ID lacks one.
    public let registeredIDs: [String: Int64?]
    /// Registered version string per lowercased ID: the entry with the newest installedTimestamp
    /// when any entry has one, else the first entry read. Used for explanations like "superseded by 2.11.0".
    public let registeredVersions: [String: String]
    /// Lowercased folder names listed in `.obsolete`.
    public let obsoleteFolderNames: Set<String>
    /// Number of registry files read (the default one plus one per profile).
    public let registryCount: Int
    /// Newest modification date across all registry files read; nil if unreadable.
    public let registryModifiedAt: Date?
    public let folders: [EditorExtensionFolder]

    public init(
        editor: EditorDefinition,
        registeredFolderNames: Set<String>,
        registeredIDs: [String: Int64?],
        registeredVersions: [String: String],
        obsoleteFolderNames: Set<String>,
        registryCount: Int,
        registryModifiedAt: Date?,
        folders: [EditorExtensionFolder]
    ) {
        self.editor = editor
        self.registeredFolderNames = registeredFolderNames
        self.registeredIDs = registeredIDs
        self.registeredVersions = registeredVersions
        self.obsoleteFolderNames = obsoleteFolderNames
        self.registryCount = registryCount
        self.registryModifiedAt = registryModifiedAt
        self.folders = folders
    }
}

extension EditorExtensionSnapshot {
    /// Merges snapshots of editors that share one extensions directory. Folders and
    /// the attributed editor come from the first; registrations are unioned, with a
    /// nil (unknown) stamp dominating so a folder is only ever held back more.
    static func merged(_ snapshots: [EditorExtensionSnapshot]) -> EditorExtensionSnapshot? {
        guard let first = snapshots.first else { return nil }
        var ids: [String: Int64?] = [:]
        var versions: [String: String] = [:]
        var newestVersionStamp: [String: Int64] = [:]
        for snap in snapshots {
            for (id, stamp) in snap.registeredIDs {
                if let existing = ids[id] {
                    if let a = existing, let b = stamp { ids[id] = max(a, b) } else { ids[id] = .some(nil) }
                } else {
                    ids[id] = stamp
                }
                let rank = stamp ?? Int64.min
                if versions[id] == nil || rank > newestVersionStamp[id] ?? Int64.min {
                    if let version = snap.registeredVersions[id] {
                        versions[id] = version
                        newestVersionStamp[id] = rank
                    }
                }
            }
        }
        let dates = snapshots.map(\.registryModifiedAt)
        return EditorExtensionSnapshot(
            editor: first.editor,
            registeredFolderNames: snapshots.reduce(into: Set<String>()) { $0.formUnion($1.registeredFolderNames) },
            registeredIDs: ids,
            registeredVersions: versions,
            obsoleteFolderNames: snapshots.reduce(into: Set<String>()) { $0.formUnion($1.obsoleteFolderNames) },
            registryCount: snapshots.reduce(0) { $0 + $1.registryCount },
            registryModifiedAt: dates.contains { $0 == nil } ? nil : dates.compactMap { $0 }.max(),
            folders: first.folders
        )
    }
}
