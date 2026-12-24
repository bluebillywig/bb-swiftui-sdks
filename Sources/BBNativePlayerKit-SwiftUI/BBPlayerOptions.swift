import Foundation

/// Type-safe configuration options for ``BBNativePlayer`` and ``BBNativeRenderer``.
///
/// Replaces the untyped `[String: Any]?` options dictionary with compile-time checked properties.
/// Use ``custom`` as an escape hatch for any options not yet covered by typed properties.
public struct BBPlayerOptions: @unchecked Sendable {
    public var autoPlay: Bool?
    public var muted: Bool?
    public var noChromeCast: Bool?
    public var noStats: Bool?
    public var commercials: Bool?
    public var continueWatching: Bool?
    public var forceFullscreenLandscape: Bool?
    public var allowCollapseExpand: Bool?
    public var showChromeCastMiniControlsInPlayer: Bool?
    public var showDescription: Bool?
    public var waitForCmp: Bool?
    public var handleConsentManagement: Bool?
    public var tagForUnderAgeOfConsent: Bool?
    public var consentString: String?
    public var consentGdprApplies: Int?
    public var consentCmpVersion: Int?
    public var adsystemPpid: String?
    public var adsystemBuid: String?
    /// The app's Adobe Experience Cloud ID (38 digits), from `Identity.getExperienceCloudId`, for the player's Adobe media tracking.
    public var adobeAnalyticsEcid: String?
    /// Custom parameters to add to ad tag URLs. Keys should NOT include the "adTagUrlParam_" prefix.
    public var adTagUrlParams: [String: String]?
    /// Escape hatch for custom or undocumented options. Typed properties take precedence.
    /// - Important: Values must be Sendable types (String, Bool, Int, Double, Array/Dictionary of Sendable values).
    public var custom: [String: Any]?

    public init(
        autoPlay: Bool? = nil,
        muted: Bool? = nil,
        noChromeCast: Bool? = nil,
        noStats: Bool? = nil,
        commercials: Bool? = nil,
        continueWatching: Bool? = nil,
        forceFullscreenLandscape: Bool? = nil,
        allowCollapseExpand: Bool? = nil,
        showChromeCastMiniControlsInPlayer: Bool? = nil,
        showDescription: Bool? = nil,
        waitForCmp: Bool? = nil,
        handleConsentManagement: Bool? = nil,
        tagForUnderAgeOfConsent: Bool? = nil,
        consentString: String? = nil,
        consentGdprApplies: Int? = nil,
        consentCmpVersion: Int? = nil,
        adsystemPpid: String? = nil,
        adsystemBuid: String? = nil,
        adobeAnalyticsEcid: String? = nil,
        adTagUrlParams: [String: String]? = nil,
        custom: [String: Any]? = nil
    ) {
        self.autoPlay = autoPlay
        self.muted = muted
        self.noChromeCast = noChromeCast
        self.noStats = noStats
        self.commercials = commercials
        self.continueWatching = continueWatching
        self.forceFullscreenLandscape = forceFullscreenLandscape
        self.allowCollapseExpand = allowCollapseExpand
        self.showChromeCastMiniControlsInPlayer = showChromeCastMiniControlsInPlayer
        self.showDescription = showDescription
        self.waitForCmp = waitForCmp
        self.handleConsentManagement = handleConsentManagement
        self.tagForUnderAgeOfConsent = tagForUnderAgeOfConsent
        self.consentString = consentString
        self.consentGdprApplies = consentGdprApplies
        self.consentCmpVersion = consentCmpVersion
        self.adsystemPpid = adsystemPpid
        self.adsystemBuid = adsystemBuid
        self.adobeAnalyticsEcid = adobeAnalyticsEcid
        self.adTagUrlParams = adTagUrlParams
        self.custom = custom
    }

    internal func toDict() -> [String: Any]? {
        // Apply custom first so typed properties take precedence
        var dict: [String: Any] = custom ?? [:]

        if let autoPlay { dict["autoPlay"] = autoPlay }
        if let muted { dict["muted"] = muted }
        if let noChromeCast { dict["noChromeCast"] = noChromeCast }
        if let noStats { dict["noStats"] = noStats }
        if let commercials { dict["commercials"] = commercials }
        if let continueWatching { dict["continueWatching"] = continueWatching }
        if let forceFullscreenLandscape { dict["forceFullscreenLandscape"] = forceFullscreenLandscape }
        if let allowCollapseExpand { dict["allowCollapseExpand"] = allowCollapseExpand }
        if let showChromeCastMiniControlsInPlayer { dict["showChromeCastMiniControlsInPlayer"] = showChromeCastMiniControlsInPlayer }
        if let showDescription { dict["showDescription"] = showDescription }
        if let waitForCmp { dict["waitForCmp"] = waitForCmp }
        if let handleConsentManagement { dict["handleConsentManagement"] = handleConsentManagement }
        if let tagForUnderAgeOfConsent { dict["tagForUnderAgeOfConsent"] = tagForUnderAgeOfConsent }
        if let consentString { dict["consent_string"] = consentString }
        if let consentGdprApplies { dict["consent_gdprApplies"] = consentGdprApplies }
        if let consentCmpVersion { dict["consent_cmpVersion"] = consentCmpVersion }
        if let adsystemPpid { dict["adsystem_ppid"] = adsystemPpid }
        if let adsystemBuid { dict["adsystem_buid"] = adsystemBuid }
        if let adobeAnalyticsEcid { dict["adobeAnalytics_ecid"] = adobeAnalyticsEcid }
        if let adTagUrlParams {
            for (k, v) in adTagUrlParams {
                dict["adTagUrlParam_\(k)"] = v
            }
        }

        return dict.isEmpty ? nil : dict
    }
}
