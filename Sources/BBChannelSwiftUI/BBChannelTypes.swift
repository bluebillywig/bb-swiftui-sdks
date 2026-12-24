import Foundation

// MARK: - AnyCodable

/// A type-erased Codable wrapper for arbitrary JSON values.
/// Used for properties/data fields that contain dynamic JSON.
/// @unchecked Sendable: acceptable because the wrapped value is always created from
/// JSON parsing and only contains value types (Bool, Int, Double, String, Array, Dict).
public struct AnyCodable: Codable, @unchecked Sendable {
    public let value: Any

    public init(_ value: Any) {
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            value = NSNull()
        } else if let bool = try? container.decode(Bool.self) {
            value = bool
        } else if let int = try? container.decode(Int.self) {
            value = int
        } else if let double = try? container.decode(Double.self) {
            value = double
        } else if let string = try? container.decode(String.self) {
            value = string
        } else if let array = try? container.decode([AnyCodable].self) {
            value = array.map(\.value)
        } else if let dict = try? container.decode([String: AnyCodable].self) {
            value = dict.mapValues(\.value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "AnyCodable: unsupported type"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch value {
        case is NSNull:
            try container.encodeNil()
        case let bool as Bool:
            try container.encode(bool)
        case let int as Int:
            try container.encode(int)
        case let double as Double:
            try container.encode(double)
        case let string as String:
            try container.encode(string)
        case let array as [Any]:
            try container.encode(array.map { AnyCodable($0) })
        case let dict as [String: Any]:
            try container.encode(dict.mapValues { AnyCodable($0) })
        default:
            try container.encodeNil()
        }
    }
}

// MARK: - Navigation

/// Page types for channel navigation
public enum BBPageType: String, Codable, Sendable {
    case main
    case detailPage
    case overviewPage
    case searchPage
}

/// Full navigation state for deep linking, state persistence, and navigation control.
public struct BBNavigationState: Codable, Sendable, Equatable {
    /// Current page type
    public var pageType: BBPageType

    /// Entity ID when viewing detail/overview page
    public var contentId: String?

    /// Entity type: 'mediaclip' or 'mediacliplist'
    public var contentType: String?

    /// Search query when on search page
    public var searchQuery: String?

    /// Whether navigated from clicking a search result
    public var clickedSearchResult: Bool?

    /// Block ID that initiated the navigation
    public var blockId: String?

    /// Context identifier for player context
    public var contextId: String?

    /// Playout name for the detail page player
    public var playout: String?

    /// Collection ID when viewing playlist collection item
    public var collectionId: String?

    /// Sub-channel ID in multi-channel mode
    public var subChannelId: String?

    public init(
        pageType: BBPageType = .main,
        contentId: String? = nil,
        contentType: String? = nil,
        searchQuery: String? = nil,
        clickedSearchResult: Bool? = nil,
        blockId: String? = nil,
        contextId: String? = nil,
        playout: String? = nil,
        collectionId: String? = nil,
        subChannelId: String? = nil
    ) {
        self.pageType = pageType
        self.contentId = contentId
        self.contentType = contentType
        self.searchQuery = searchQuery
        self.clickedSearchResult = clickedSearchResult
        self.blockId = blockId
        self.contextId = contextId
        self.playout = playout
        self.collectionId = collectionId
        self.subChannelId = subChannelId
    }
}

// MARK: - Media

/// Media clip entity information.
/// In native mode, when a user clicks a thumbnail, the SDK sends this info
/// so the app can launch a native player.
public struct BBMediaInfo: Codable, Sendable {
    /// JSON URL for loading the media in a native player
    public var jsonUrl: String

    /// Entity ID for loading via loadWithContentIdAndType
    public var entityId: String?

    /// Entity type ('mediaclip', 'mediacliplist', 'project')
    public var entityType: String?

    /// Playout configuration ID used for this media
    public var playoutId: String?

    /// Whether the media should autoplay when loaded
    public var autoplay: Bool?

    /// Thumbnail URL for the media
    public var thumbnailUrl: String?

    /// Tiny thumbnail URL for blurred background
    public var blurredThumbnailUrl: String?

    /// Media title
    public var title: String?

    /// Media type - video or audio
    public var mediaType: String?

    /// Target player block ID (e.g. 'player', 'detailPage', 'overviewPage')
    public var playerBlockId: String?

    /// Whether this media is from an inline player block
    public var isInlinePlayer: Bool?

    /// Block ID of the inline player that triggered this play request
    public var blockId: String?

    /// Index of the item in the playlist
    public var listIndex: Int?

    /// Background color for native container (from channel CSS vars)
    public var backgroundColor: String?

    /// Text color for native container (from channel CSS vars)
    public var textColor: String?

    /// Whether to show blurred thumbnail as background
    public var showThumbnailAsBackground: Bool?

    /// Type of the entity being played (e.g., 'MediaClip')
    public var contextEntityType: String?

    /// ID of the entity being played
    public var contextEntityId: String?

    /// Type of the collection containing the entity
    public var contextCollectionType: String?

    /// ID of the collection (playlist) containing the entity
    public var contextCollectionId: String?

    public init(jsonUrl: String) {
        self.jsonUrl = jsonUrl
    }
}

// MARK: - Error

/// Error event data
public struct BBErrorEvent: Codable, Sendable {
    public var code: String
    public var message: String
    /// Extra context, set for `WEBVIEW_PROCESS_TERMINATED`; `nil` for page-reported errors
    public var details: BBErrorDetails?

    public init(code: String, message: String, details: BBErrorDetails? = nil) {
        self.code = code
        self.message = message
        self.details = details
    }

    private enum CodingKeys: String, CodingKey { case code, message, details }

    /// Page-reported errors may carry `details` of any shape; one that is not a
    /// ``BBErrorDetails`` must not drop the whole error, so it decodes to `nil`.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        message = try c.decode(String.self, forKey: .message)
        details = try? c.decodeIfPresent(BBErrorDetails.self, forKey: .details)
    }
}

/// Context for a `WEBVIEW_PROCESS_TERMINATED` error (mirrors RN `details`)
public struct BBErrorDetails: Codable, Sendable, Equatable {
    /// Why the WebView stopped, e.g. `content-process-terminated`
    public var reason: String
    /// Whether the SDK is reloading the channel automatically (`false` once it gives up)
    public var recovering: Bool

    public init(reason: String, recovering: Bool) {
        self.reason = reason
        self.recovering = recovering
    }
}

// MARK: - Search

/// Search event data
public struct BBSearchEvent: Codable, Sendable {
    public var query: String?
    public var resultCount: Int?

    public init(query: String? = nil, resultCount: Int? = nil) {
        self.query = query
        self.resultCount = resultCount
    }
}

// MARK: - Player State

/// Player state information
public struct BBPlayerStateSnapshot: Codable, Sendable {
    public var isPlaying: Bool?
    public var currentTime: Double?
    public var duration: Double?
    public var volume: Double?
    public var isMuted: Bool?
    public var isFullscreen: Bool?
    public var playerId: String?

    public init() {}
}

/// Player state change event (from PLAYER_STATE message)
public struct BBPlayerStateEvent: Codable, Sendable {
    public let state: String
    public let playerId: String?

    public init(state: String, playerId: String? = nil) {
        self.state = state
        self.playerId = playerId
    }
}

/// Registered player information
public struct BBRegisteredPlayer: Codable, Sendable {
    /// Unique player ID (e.g., 'detailPage', 'player', or block ID)
    public var id: String

    /// Whether this player is currently active
    public var isActive: Bool

    /// Current player state (nil if player not ready)
    public var state: BBPlayerStateSnapshot?

    public init(id: String, isActive: Bool, state: BBPlayerStateSnapshot? = nil) {
        self.id = id
        self.isActive = isActive
        self.state = state
    }
}

// MARK: - Player Events

/// Generic player event with type and arbitrary data.
/// @unchecked Sendable: data dict is created from JSON parsing, contains only value types.
public struct BBPlayerEvent: @unchecked Sendable {
    public var type: String
    public var data: [String: Any]

    public init(type: String, data: [String: Any]) {
        self.type = type
        self.data = data
    }
}

/// Time update event data
public struct BBTimeUpdateEvent: Codable, Sendable {
    public var currentTime: Double
    public var duration: Double
    public var progress: Double?
    public var playerId: String?

    public init(currentTime: Double, duration: Double) {
        self.currentTime = currentTime
        self.duration = duration
    }
}

/// Clip loaded event data (raw JSON passthrough).
/// @unchecked Sendable: raw dict is created from JSON parsing, contains only value types.
public struct BBClipLoadedEvent: @unchecked Sendable {
    public var raw: [String: Any]

    public init(raw: [String: Any] = [:]) {
        self.raw = raw
    }
}

/// Ad event data (raw JSON passthrough).
/// @unchecked Sendable: raw dict is created from JSON parsing, contains only value types.
public struct BBAdEvent: @unchecked Sendable {
    public var raw: [String: Any]

    public init(raw: [String: Any] = [:]) {
        self.raw = raw
    }
}

/// Analytics event data.
/// @unchecked Sendable: properties dict is created from JSON parsing, contains only value types.
public struct BBAnalyticsEvent: @unchecked Sendable {
    /// Player session ID
    public var sessionId: String?

    /// Event code (e.g. 'st', 'pg', 'fn', 'pa', 'rs', 'se', 'it', 'xst', 'xit', 'xcl')
    public var eventCode: String

    /// Full event properties - structure varies by event type
    public var properties: [String: Any]

    public init(eventCode: String, sessionId: String? = nil, properties: [String: Any] = [:]) {
        self.eventCode = eventCode
        self.sessionId = sessionId
        self.properties = properties
    }
}

// MARK: - Navigation Event

/// Navigation event data (onNavigate callback)
public struct BBNavigationEvent: Sendable {
    public var pageType: String
    public var contentId: String?
    public var contentType: String?
    public var entity: BBMediaInfo?
    public var state: BBNavigationState?
    public var canGoBack: Bool
    public var stackDepth: Int

    public init(
        pageType: String,
        canGoBack: Bool = false,
        stackDepth: Int = 0,
        contentId: String? = nil,
        contentType: String? = nil,
        entity: BBMediaInfo? = nil,
        state: BBNavigationState? = nil
    ) {
        self.pageType = pageType
        self.canGoBack = canGoBack
        self.stackDepth = stackDepth
        self.contentId = contentId
        self.contentType = contentType
        self.entity = entity
        self.state = state
    }
}

// MARK: - Options

/// Configuration options for the BBChannel component
public struct BBChannelOptions: Sendable {
    /// Enable/disable autoplay for videos (default: true)
    public var autoPlay: Bool

    /// Show/hide the search bar (default: true)
    public var searchBar: Bool

    /// Disable analytics/statistics (default: false)
    public var noStats: Bool

    /// JWT token for authenticated content
    public var jwt: String?

    /// RPC token for authenticated content
    public var rpcToken: String?

    /// Custom playout configuration name
    public var playout: String?

    /// Initial content to play (clip ID)
    public var contentId: String?

    /// Initial content type
    public var contentType: String?

    /// Custom bundle URL for channel-native.js (must be *.bluebillywig.com)
    public var bundleUrl: String?

    /// Bundled native-bridge.js content (inlined in HTML, skips CDN fetch)
    public var bundledNativeBridgeJS: String?

    /// Bundled channel.js content (inlined in HTML, skips CDN fetch)
    public var bundledChannelJS: String?

    /// Enable native player mode (triggers NativePlayerStrategy in web channel)
    public var nativePlayerMode: Bool

    public init(
        autoPlay: Bool = true,
        searchBar: Bool = true,
        noStats: Bool = false,
        jwt: String? = nil,
        rpcToken: String? = nil,
        playout: String? = nil,
        contentId: String? = nil,
        contentType: String? = nil,
        bundleUrl: String? = nil,
        bundledNativeBridgeJS: String? = nil,
        bundledChannelJS: String? = nil,
        nativePlayerMode: Bool = true
    ) {
        self.autoPlay = autoPlay
        self.searchBar = searchBar
        self.noStats = noStats
        self.jwt = jwt
        self.rpcToken = rpcToken
        self.playout = playout
        self.contentId = contentId
        self.contentType = contentType
        self.bundleUrl = bundleUrl
        self.bundledNativeBridgeJS = bundledNativeBridgeJS
        self.bundledChannelJS = bundledChannelJS
        self.nativePlayerMode = nativePlayerMode
    }
}

// MARK: - Player Lifecycle

/// Native player lifecycle state
public enum BBChannelPlayerState: String, Sendable {
    case idle
    case loading
    case playing
    case paused
    case ended
}
