import Testing
@testable import GargantuaCore

@Suite("Disk Explorer trash audit")
struct DiskExplorerTrashAuditTests {
    @Test("A trashed item is logged with its size and where it landed")
    func auditEntryRecordsTrashedItem() throws {
        let entry = DiskExplorerTrashPolicy.auditEntry(
            path: "/Users/me/big.iso", size: 4096, trashPath: "/Users/me/.Trash/big.iso"
        )

        #expect(entry.tool == "disk-explorer")
        #expect(entry.command == "send-to-trash")
        let file = try #require(entry.files.first)
        #expect(file.path == "/Users/me/big.iso")
        #expect(file.trashPath == "/Users/me/.Trash/big.iso")
        #expect(entry.bytesFreed == 4096)
        #expect(entry.cleanupMethod == .trash)
        #expect(entry.safetyLevel == .review)
        #expect(entry.status == .completed)
    }
}
