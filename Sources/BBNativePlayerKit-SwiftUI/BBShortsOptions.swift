import Foundation

/// Type-safe configuration options for ``BBNativeShorts``.
///
/// Use ``custom`` as an escape hatch for any options not yet covered by typed properties.
public struct BBShortsOptions: @unchecked Sendable {
    /// The display format: `"full"`, `"list"`, or `"player"`.
    public var displayFormat: String?
    public var shelfStartSpacing: Int?
    public var shelfEndSpacing: Int?
    /// The app's Adobe Experience Cloud ID (38 digits), from `Identity.getExperienceCloudId`, for the players' Adobe media tracking.
    public var adobeAnalyticsEcid: String?
    /// - Important: Values must be Sendable types (String, Bool, Int, Double, Array/Dictionary of Sendable values).
    public var custom: [String: Any]?

    public init(
        displayFormat: String? = nil,
        shelfStartSpacing: Int? = nil,
        shelfEndSpacing: Int? = nil,
        adobeAnalyticsEcid: String? = nil,
        custom: [String: Any]? = nil
    ) {
        self.displayFormat = displayFormat
        self.shelfStartSpacing = shelfStartSpacing
        self.shelfEndSpacing = shelfEndSpacing
        self.adobeAnalyticsEcid = adobeAnalyticsEcid
        self.custom = custom
    }

    internal func toDict() -> [String: Any]? {
        // Apply custom first so typed properties take precedence
        var dict: [String: Any] = custom ?? [:]

        if let displayFormat { dict["displayFormat"] = displayFormat }
        if let shelfStartSpacing { dict["shelfStartSpacing"] = shelfStartSpacing }
        if let shelfEndSpacing { dict["shelfEndSpacing"] = shelfEndSpacing }
        if let adobeAnalyticsEcid { dict["adobeAnalytics_ecid"] = adobeAnalyticsEcid }

        return dict.isEmpty ? nil : dict
    }
}
