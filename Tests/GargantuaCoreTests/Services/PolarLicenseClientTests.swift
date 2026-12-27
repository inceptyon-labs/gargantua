import Foundation
import Testing
@testable import GargantuaLicensing

@Suite("PolarLicenseClient")
struct PolarLicenseClientTests {

    private static let activateBody = """
    {"id": "act_1", "license_key": {"status": "granted"}}
    """

    /// Polar's body for a key or activation it doesn't have.
    private static let resourceNotFoundBody = #"{"error": "ResourceNotFound", "detail": "Not found"}"#
    /// Polar's body for an API version it doesn't serve (any more).
    private static let versionRemovedBody = #"{"detail": "Not Found"}"#

    /// Polar removes each API version after about nine months, so a pinned build
    /// stops working once its version goes. No request may carry a pin.
    @Test("no request sends Polar-Version, so shipped builds outlive any one API version")
    func sendsNoPolarVersionHeader() async throws {
        let captured = UncheckedSendableBox<[URLRequest]>([])
        let (session, key) = MockURLProtocol.makeSession { request in
            captured.value.append(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: [:])!
            return (Data(Self.activateBody.utf8), response)
        }
        defer { MockURLProtocol.removeHandler(for: key) }
        let client = PolarLicenseClient(session: session)

        _ = try await client.activate(key: "k", label: "Mac", meta: [:])
        _ = try? await client.validate(key: "k", activationId: "act_1")
        try? await client.deactivate(key: "k", activationId: "act_1")

        #expect(captured.value.count == 3)
        for request in captured.value {
            #expect(request.value(forHTTPHeaderField: "Polar-Version") == nil)
        }
    }

    @Test("only a ResourceNotFound 404 means the key is gone", arguments: [
        (resourceNotFoundBody, PolarLicenseError.notFound),
        (versionRemovedBody, PolarLicenseError.server(404, "Not Found")),
        ("<html>Not Found</html>", PolarLicenseError.server(404, "Unexpected error")),
    ])
    func mapsNotFoundByBody(body: String, expected: PolarLicenseError) async throws {
        let (session, key) = Self.makeSession(status: 404, body: body)
        defer { MockURLProtocol.removeHandler(for: key) }
        let client = PolarLicenseClient(session: session)

        await #expect(throws: expected) {
            try await client.activate(key: "k", label: "Mac", meta: [:])
        }
        await #expect(throws: expected) {
            try await client.validate(key: "k", activationId: "act_1")
        }
        await #expect(throws: expected) {
            try await client.deactivate(key: "k", activationId: "act_1")
        }
    }

    @Test("revalidate keeps the receipt when Polar has removed the API version")
    func revalidateKeepsReceiptAfterVersionRemoved() async throws {
        let (session, key) = Self.makeSession(status: 404, body: Self.versionRemovedBody)
        defer { MockURLProtocol.removeHandler(for: key) }
        let store = try Self.makeLicensedStore(session: session)

        await #expect(throws: PolarLicenseError.server(404, "Not Found")) {
            try await store.revalidate()
        }
        #expect(store.loadCachedReceipt()?.key == "GARG-1")
    }

    @Test("revalidate clears the receipt when Polar no longer has the key")
    func revalidateClearsReceiptAfterResourceNotFound() async throws {
        let (session, key) = Self.makeSession(status: 404, body: Self.resourceNotFoundBody)
        defer { MockURLProtocol.removeHandler(for: key) }
        let store = try Self.makeLicensedStore(session: session)

        #expect(try await store.revalidate() == nil)
        #expect(store.loadCachedReceipt() == nil)
    }

    @Test("a key issued for another product's benefit is refused, and its activation slot released")
    func refusesKeyForAnotherBenefit() async throws {
        let endpoints = UncheckedSendableBox<[String]>([])
        let (session, key) = MockURLProtocol.makeSession { request in
            let endpoint = request.url!.lastPathComponent
            endpoints.value.append(endpoint)
            let body: String
            switch endpoint {
            case "activate": body = #"{"id": "act_1", "license_key": {"status": "granted", "benefit_id": "other-benefit"}}"#
            case "validate": body = #"{"status": "granted", "benefit_id": "other-benefit"}"#
            default: body = ""
            }
            let status = endpoint == "deactivate" ? 204 : 200
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: [:])!
            return (Data(body.utf8), response)
        }
        defer { MockURLProtocol.removeHandler(for: key) }
        let client = PolarLicenseClient(expectedBenefitID: "gargantua-benefit", session: session)

        await #expect(throws: PolarLicenseError.wrongProduct) {
            try await client.activate(key: "k", label: "Mac", meta: [:])
        }
        // Polar allocated the slot before the client saw the benefit, so the
        // refusal has to hand it back.
        #expect(endpoints.value == ["activate", "deactivate"])

        await #expect(throws: PolarLicenseError.wrongProduct) {
            try await client.validate(key: "k", activationId: "act_1")
        }
        #expect(endpoints.value.last == "validate")
    }

    @Test("the pinned benefit, or an omitted benefit_id, activates normally")
    func acceptsPinnedOrOmittedBenefit() async throws {
        let bodies = UncheckedSendableBox<[String]>([
            #"{"id": "act_1", "license_key": {"status": "granted", "benefit_id": "gargantua-benefit"}}"#,
            #"{"id": "act_2", "license_key": {"status": "granted"}}"#,
        ])
        let (session, key) = MockURLProtocol.makeSession { request in
            let body = bodies.value.removeFirst()
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: [:])!
            return (Data(body.utf8), response)
        }
        defer { MockURLProtocol.removeHandler(for: key) }
        let client = PolarLicenseClient(expectedBenefitID: "gargantua-benefit", session: session)

        let pinned = try await client.activate(key: "k", label: "Mac", meta: [:])
        #expect(pinned.benefitID == "gargantua-benefit")
        let omitted = try await client.activate(key: "k", label: "Mac", meta: [:])
        #expect(omitted.benefitID == nil)
    }

    private static func makeSession(status: Int, body: String) -> (URLSession, String) {
        MockURLProtocol.makeSession { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: [:])!
            return (Data(body.utf8), response)
        }
    }

    /// A store holding a granted receipt, wired to a real client on `session`.
    private static func makeLicensedStore(session: URLSession) throws -> LicenseStore {
        let store = LicenseStore(
            storage: InMemoryLicenseReceiptStorage(),
            legacyFileURL: nil,
            migrationMarker: InMemoryLicenseMigrationMarker(),
            client: PolarLicenseClient(session: session)
        )
        try store.save(LicenseReceipt(
            key: "GARG-1", activationId: "act_1", email: nil, name: nil,
            status: .granted, activatedAt: Date(), lastValidated: Date()
        ))
        return store
    }
}
