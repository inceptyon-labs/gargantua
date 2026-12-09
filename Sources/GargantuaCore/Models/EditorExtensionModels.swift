import Foundation

/// A VS Code-family editor whose extensions live under a dot-directory in `$HOME`.
public struct EditorDefinition: Sendable, Equatable {
    public let id: String
    public let displayName: String
    public let extensionsDirectory: URL
    public let userDataDirectory: URL
    /// App bundle names (e.g. `Visual Studio Code.app`) used to detect the running editor from process executable paths.
    public let appBundleNames: [String]

    public init(id: String, displayName: String, extensionsDirectory: URL, userDataDirectory: URL, appBundleNames: [String]) {
        self.id = id
        self.displayName = displayName
        self.extensionsDirectory = extensionsDirectory
        self.userDataDirectory = userDataDirectory
        self.appBundleNames = appBundleNames
    }

    public static func defaults(homeDirectory home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [EditorDefinition] {
        let support = home.appendingPathComponent("Library/Application Support", isDirectory: true)
        func editor(_ id: String, _ name: String, _ dot: String, _ data: String, _ apps: [String]) -> EditorDefinition {
            EditorDefinition(
                id: id,
                displayName: name,
                extensionsDirectory: home.appendingPathComponent("\(dot)/extensions", isDirectory: true),
                userDataDirectory: support.appendingPathComponent(data, isDirectory: true),
                appBundleNames: apps
            )
        }
        return [
            editor("vscode", "VS Code", ".vscode", "Code", ["Visual Studio Code.app"]),
            editor("vscode-insiders", "VS Code Insiders", ".vscode-insiders", "Code - Insiders", ["Visual Studio Code - Insiders.app"]),
            editor("vscodium", "VSCodium", ".vscode-oss", "VSCodium", ["VSCodium.app"]),
            editor("cursor", "Cursor", ".cursor", "Cursor", ["Cursor.app"]),
            editor("windsurf", "Windsurf", ".windsurf", "Windsurf", ["Windsurf.app"]),
            editor("antigravity", "Antigravity", ".antigravity", "Antigravity", ["Antigravity.app"]),
            editor("antigravity-ide", "Antigravity IDE", ".antigravity-ide", "Antigravity IDE", ["Antigravity IDE.app"]),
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
