import Foundation

/// Identifies one editor extension install (or its leftovers) for the Smart Uninstaller.
public struct EditorExtensionReference: Codable, Sendable, Equatable {
    /// `EditorDefinition.id` of the group's first editor.
    public let editorID: String
    public let editorName: String
    /// Lowercased `publisher.name`.
    public let extensionID: String
    /// Part of `extensionID` before the first ".".
    public let publisher: String
    /// nil for remnants-only items.
    public let version: String?
    public let userDataDirectory: String
    public let extensionsDirectory: String
    /// Installed editor `.app`, if found (for the CLI).
    public let editorAppPath: String?
    /// CLI binary name inside `<app>/Contents/Resources/app/bin`.
    public let cliName: String?
    /// Named profiles whose registry lists this id (not the default profile).
    public let profileNames: [String]
    /// The same id is registered in another editor group.
    public let sharedWithOtherInstalls: Bool
    /// Every id registered in any editor group, minus this one (used by the shared-data guard).
    public let otherRegisteredExtensionIDs: Set<String>

    public init(
        editorID: String,
        editorName: String,
        extensionID: String,
        publisher: String,
        version: String?,
        userDataDirectory: String,
        extensionsDirectory: String,
        editorAppPath: String?,
        cliName: String?,
        profileNames: [String],
        sharedWithOtherInstalls: Bool,
        otherRegisteredExtensionIDs: Set<String>
    ) {
        self.editorID = editorID
        self.editorName = editorName
        self.extensionID = extensionID
        self.publisher = publisher
        self.version = version
        self.userDataDirectory = userDataDirectory
        self.extensionsDirectory = extensionsDirectory
        self.editorAppPath = editorAppPath
        self.cliName = cliName
        self.profileNames = profileNames
        self.sharedWithOtherInstalls = sharedWithOtherInstalls
        self.otherRegisteredExtensionIDs = otherRegisteredExtensionIDs
    }
}
