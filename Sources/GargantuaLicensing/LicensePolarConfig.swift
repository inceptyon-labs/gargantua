import Foundation

/// Static Polar.sh configuration. Only public identifiers live here — the
/// license-key activate/validate/deactivate endpoints are public (no bearer
/// token), so nothing in this file is a secret. The organization ID is a
/// public UUID and the checkout URL is shareable.
public enum LicensePolarConfig {
    /// Inceptyon Labs LLC organization (slug: inceptyon-labs-llc). Public UUID.
    public static let organizationID = "06a0b65b-785b-4970-bef8-8ebf6274f719"

    /// Production API. Swap to `https://sandbox-api.polar.sh/v1` to develop
    /// against Polar's isolated sandbox environment.
    ///
    /// Requests deliberately send no `Polar-Version`, so they use whichever
    /// version Polar calls "Current". Polar removes a version about nine months
    /// after it appears and answers 404 from then on, which would lock out every
    /// install still pinned to it. Following Current means a response can change
    /// under a shipped build, so `PolarLicenseClient` decodes only the fields it
    /// needs and treats the rest as optional.
    public static let apiBaseURL = URL(string: "https://api.polar.sh/v1")!

    /// The `license_keys` benefit on the Gargantua product. Polar scopes keys
    /// to the organization, so without this pin a key sold for any other
    /// product under Inceptyon Labs would unlock this app.
    public static let licenseBenefitID = "0afeb9d1-5b62-43cc-b1f8-59c7c30618d7"

    /// Hosted checkout link for the Gargantua product. Opened by the "Buy" CTA.
    public static let checkoutURL = URL(
        string: "https://buy.polar.sh/polar_cl_NrgUcsS3Cz6LespqGpiQ42pYnpdo8vi345tYG0uglbC"
    )!

    /// Polar's hosted customer portal for Inceptyon Labs LLC (slug:
    /// inceptyon-labs-llc). Customers log in with their purchase email (Polar
    /// mails a one-time code) and can deactivate stale device activations
    /// themselves — the self-serve remedy when a reinstalled or replaced Mac
    /// orphans an activation slot and reactivation hits the 3-Mac limit.
    public static let customerPortalURL = URL(
        string: "https://polar.sh/inceptyon-labs-llc/portal"
    )!

    /// How long a cached `granted` validation is trusted without re-checking
    /// the server. Keeps the app usable offline; the background revalidation
    /// extends this window whenever the app is online. 14 days.
    public static let validationGraceInterval: TimeInterval = 14 * 24 * 60 * 60
}
