import Foundation
import GargantuaLicensing
import Testing
@testable import GargantuaCore

extension CleanupResultTests {
    @Test("a link whose target is gone is removed, not reported as already gone")
    @MainActor
    func removesBrokenLink() async throws {
        let link = FileManager.default.temporaryDirectory
            .appendingPathComponent("gargantua-broken-link-\(UUID().uuidString)")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/nonexistent/target")
        defer { try? FileManager.default.removeItem(at: link) }

        let item = makeItem(id: "link", path: link.path, size: 1)
        let result = await CleanupEngine().clean([item], method: .delete, authorization: .unchecked(.deepClean))

        #expect(result.allSucceeded)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) == nil)
    }
}
