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
    /// False when some editor's registry couldn't be read, so `otherRegisteredExtensionIDs` may be incomplete.
    public let inventoryComplete: Bool
    /// The default profile's registry lists this id (so the CLI runs without `--profile`).
    public let inDefaultProfile: Bool
    /// User-data directories of the other editors sharing this extensions folder.
    public let additionalUserDataDirectories: [String]
    /// Every located editor `.app` in the group (the reload check runs against all of them).
    public let memberAppPaths: [String]

    private static let idPattern = try? NSRegularExpression(pattern: "^[a-z0-9][a-z0-9-]*\\.[a-z0-9][a-z0-9._-]*$")

    /// Lowercased `publisher.name` with no path separators, wildcards or `..`.
    public static func isValidExtensionID(_ id: String) -> Bool {
        guard !id.contains(".."), let idPattern else { return false }
        let range = NSRange(id.startIndex..., in: id)
        return idPattern.firstMatch(in: id, range: range) != nil
    }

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
        otherRegisteredExtensionIDs: Set<String>,
        inventoryComplete: Bool = true,
        inDefaultProfile: Bool = true,
        additionalUserDataDirectories: [String] = [],
        memberAppPaths: [String] = []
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
        self.inventoryComplete = inventoryComplete
        self.inDefaultProfile = inDefaultProfile
        self.additionalUserDataDirectories = additionalUserDataDirectories
        self.memberAppPaths = memberAppPaths
    }
}
