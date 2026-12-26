import Foundation

extension DiskExplorerTrashPolicy {
    /// The audit record for an item the user trashed by hand. No rule rated
    /// it, so it's logged as `.review`.
    static func auditEntry(path: String, size: Int64, trashPath: String?) -> AuditEntry {
        AuditEntry(
            tool: "disk-explorer",
            command: "send-to-trash",
            files: [AuditFile(path: path, size: size, trashPath: trashPath)],
            safetyLevel: .review,
            confirmationMethod: .singleButton,
            cleanupMethod: .trash,
            bytesFreed: size
        )
    }
}
