import SwiftUI
import WebKit
import os.log

private let log = Logger(subsystem: "com.bluebillywig.bbchannel", category: "BBChannel")

/// Observable state holder and public API for controlling the BB Channel.
/// Equivalent to `BBChannelRef` in the React Native SDK.
///
/// Usage:
/// ```swift
/// @StateObject private var channelVM = BBChannelViewModel()
///
/// BBChannelView(
///     channelUrl: "https://demo.bbvms.com/ch/123.json",
///     viewModel: channelVM,
///     callbacks: BBChannelCallbacks(onReady: { channelVM.isReady = true })
/// )
///
/// Button("Go Back") { channelVM.goBack() }
///     .disabled(!channelVM.canGoBack)
/// ```
@MainActor
public class BBChannelViewModel: ObservableObject {
    /// Whether back navigation is possible
    @Published public var canGoBack = false

    /// Whether the channel has sent the READY message
    @Published public var isReady = false

    /// Reference to the coordinator for sending JS commands
    weak var coordinator: BBChannelView.Coordinator?

    public init() {}

    // MARK: - Navigation

    /// Navigate to a specific page ('main' or 'search')
    public func navigateTo(_ page: String) {
        let safe = safeJSString(page)
        evaluateJS("window.__bbChannelNavigateTo('\(safe)')")
    }

    /// Navigate back to the previous page
    public func goBack() {
        evaluateJS("window.__bbChannelNavigateBack()")
    }

    /// Perform a search
    public func search(_ query: String) {
        let safe = safeJSString(query)
        evaluateJS("window.__bbChannelSearch('\(safe)')")
    }

    /// Navigate to and play a specific video
    public func playVideo(_ videoId: String, type: String = "mediaclip") {
        let safeId = safeJSString(videoId)
        let safeType = safeJSString(type)
        evaluateJS("window.__bbChannelPlayVideo('\(safeId)', '\(safeType)')")
    }

    /// Navigate to a specific entity (mediaclip or mediacliplist)
    public func navigateToEntity(
        _ entityId: String,
        entityType: String,
        playout: String? = nil,
        blockId: String? = nil,
        autoPlay: Bool = true
    ) {
        let safeId = safeJSString(entityId)
        let safeType = safeJSString(entityType)
        var optsDict: [String: Any] = ["autoPlay": autoPlay]
        if let playout = playout { optsDict["playout"] = playout }
        if let blockId = blockId { optsDict["blockId"] = blockId }
        let optsJSON: String
        if let data = try? JSONSerialization.data(withJSONObject: optsDict),
           let json = String(data: data, encoding: .utf8) {
            optsJSON = json
        } else {
            optsJSON = "{\"autoPlay\":\(autoPlay)}"
        }
        evaluateJS("window.__bbChannelNavigateToEntity('\(safeId)', '\(safeType)', \(optsJSON))")
    }

    /// Navigate to a sub-channel (multi-channel mode)
    public func navigateToSubChannel(_ subChannelId: String) {
        let safe = safeJSString(subChannelId)
        evaluateJS("window.__bbChannelNavigateToSubChannel('\(safe)')")
    }

    /// Clear navigation history and go to main page
    public func resetNavigation() {
        evaluateJS("window.__bbChannelResetNavigation()")
    }

    /// Set the navigation state (for deep linking / state restoration)
    public func setNavigationState(_ state: BBNavigationState) {
        if let data = try? JSONEncoder().encode(state),
           let json = String(data: data, encoding: .utf8) {
            // The JS handler does JSON.parse(stateJson), so pass a quoted string,
            // not an object literal. Escape JSON content for the JS string literal.
            evaluateJS("window.__bbChannelSetNavigationState('\(safeJSString(json))')")
        } else {
            log.warning("Failed to encode navigation state")
        }
    }

    // MARK: - Authentication

    /// Update (or clear, with `nil`) the JWT token for authenticated content. The
    /// channel uses it for its next requests.
    ///
    /// `BBChannelWithPlayerView`'s native player follows it too. A shown player that
    /// was built without a token, or that failed (e.g. an expired token ended on
    /// embed_failed), is rebuilt with it right away, unless it is casting. Otherwise a
    /// playing clip is not interrupted; the new token applies when the player is next
    /// rebuilt: on a clip switch (which rebuilds even while casting, ending the cast),
    /// on a reopen after Back, or on a tap on the same clip after it failed (not while
    /// casting). An open modal player keeps its token until it is presented again.
    public func setJwt(_ jwt: String?) {
        runtimeJwt = .some(jwt)
        runtimeJwtChanges += 1
        let val = jwt.map { "'\(safeJSString($0))'" } ?? "null"
        evaluateJS("window.__bbChannelSetJwt(\(val))")
    }

    /// The value last passed to ``setJwt(_:)``: `nil` until `setJwt` is called, then
    /// `.some(token)` — `.some(nil)` after `setJwt(nil)`, which clears the token.
    /// Apps read it through ``BBNativePlayerJwt``.
    internal private(set) var runtimeJwt: String?? = nil

    /// Bumped by every ``setJwt(_:)``, after ``runtimeJwt`` is set: observers of
    /// `$runtimeJwtChanges` (willSet) already read the new token. A stable
    /// `Published.Publisher`, so `.onReceive` doesn't re-subscribe per body update.
    @Published internal private(set) var runtimeJwtChanges = 0

    /// The JWT for a native player: the runtime token if ``setJwt(_:)`` was called
    /// (`nil` after `setJwt(nil)`), else `fallback` (normally `options.jwt`).
    func playerJwt(fallback: String?) -> String? {
        resolvePlayerJwt(runtime: runtimeJwt, fallback: fallback)
    }

    /// The value last passed to ``setRpcToken(_:)`` (same `nil` / `.some` semantics as
    /// ``runtimeJwt``). Replayed after a WebView process recovery.
    internal private(set) var runtimeRpcToken: String?? = nil

    /// Update the RPC token for authenticated content
    public func setRpcToken(_ token: String?) {
        runtimeRpcToken = .some(token)
        let val = token.map { "'\(safeJSString($0))'" } ?? "null"
        evaluateJS("window.__bbChannelSetRpcToken(\(val))")
    }

    // MARK: - Player Control

    /// Start or resume playback
    public func play(_ playerId: String? = nil) {
        let arg = playerId.map { "'\(safeJSString($0))'" } ?? ""
        evaluateJS("window.__bbChannelPlayerPlay(\(arg))")
    }

    /// Pause playback
    public func pause(_ playerId: String? = nil) {
        let arg = playerId.map { "'\(safeJSString($0))'" } ?? ""
        evaluateJS("window.__bbChannelPlayerPause(\(arg))")
    }

    /// Seek to a specific time in the video.
    /// Invalid values (negative or non-finite) are logged and ignored. This matches
    /// the Compose SDK so iOS release builds don't silently accept bad input.
    public func seek(_ seconds: Double, playerId: String? = nil) {
        if seconds < 0.0 || !seconds.isFinite {
            log.warning("seek(\(seconds)): invalid value, ignoring (must be finite and >= 0)")
            return
        }
        let arg = playerId.map { ", '\(safeJSString($0))'" } ?? ""
        evaluateJS("window.__bbChannelPlayerSeek(\(seconds)\(arg))")
    }

    /// Set the volume level (0.0 to 1.0).
    /// Out-of-range values are clamped + logged so iOS and Android behave the same
    /// regardless of build configuration.
    public func setVolume(_ volume: Double, playerId: String? = nil) {
        let clamped = max(0.0, min(1.0, volume))
        if clamped != volume {
            log.warning("setVolume(\(volume)): clamping to \(clamped) (must be in 0.0...1.0)")
        }
        let arg = playerId.map { ", '\(safeJSString($0))'" } ?? ""
        evaluateJS("window.__bbChannelPlayerSetVolume(\(clamped)\(arg))")
    }

    /// Mute or unmute the player
    public func setMuted(_ muted: Bool, playerId: String? = nil) {
        let arg = playerId.map { ", '\(safeJSString($0))'" } ?? ""
        evaluateJS("window.__bbChannelPlayerSetMuted(\(muted)\(arg))")
    }

    /// Enter fullscreen mode
    public func enterFullscreen(_ playerId: String? = nil) {
        let arg = playerId.map { "'\(safeJSString($0))'" } ?? ""
        evaluateJS("window.__bbChannelPlayerEnterFullscreen(\(arg))")
    }

    /// Exit fullscreen mode
    public func exitFullscreen(_ playerId: String? = nil) {
        let arg = playerId.map { "'\(safeJSString($0))'" } ?? ""
        evaluateJS("window.__bbChannelPlayerExitFullscreen(\(arg))")
    }

    /// Set the active player for subsequent control calls
    public func setActivePlayer(_ playerId: String) {
        let safe = safeJSString(playerId)
        evaluateJS("window.__bbChannelSetActivePlayer('\(safe)')")
    }

    // MARK: - Detail Page

    /// Update detail page entity without triggering player (for auto-advance)
    public func updateDetailPageEntity(_ entityId: String) {
        let safe = safeJSString(entityId)
        evaluateJS("window.__bbChannelUpdateDetailEntity && window.__bbChannelUpdateDetailEntity('\(safe)')")
    }

    // MARK: - Async Queries

    /// Get the current navigation state from the WebView
    public func getNavigationState() async throws -> BBNavigationState {
        try await asyncRequest { requestId in
            "window.__bbChannelGetNavigationState && window.__bbChannelGetNavigationState('\(requestId)')"
        }
    }

    /// Get the current player state
    public func getPlayerState(playerId: String? = nil) async throws -> BBPlayerStateSnapshot? {
        let arg = playerId.map { "'\(safeJSString($0))'" } ?? "''"
        return try await asyncRequest { requestId in
            "window.__bbChannelGetPlayerState && window.__bbChannelGetPlayerState('\(requestId)', \(arg))"
        }
    }

    /// Get all registered players
    public func getPlayers() async throws -> [BBRegisteredPlayer] {
        try await asyncRequest { requestId in
            "window.__bbChannelGetPlayers && window.__bbChannelGetPlayers('\(requestId)')"
        }
    }

    // MARK: - Reload

    /// Reload the channel from fresh HTML and restart the crash-loop budget.
    /// Tokens set via `setJwt` / `setRpcToken` are replayed after the next READY.
    public func reload() {
        coordinator?.reloadFromFreshHTML()
    }

    // MARK: - Internal

    nonisolated public static let maxPendingRequests = 10
    nonisolated public static let requestTimeout: TimeInterval = 5.0
    private var requestCounter = 0
    private let sessionId = UUID().uuidString.prefix(8)

    /// Pending async request, holding type-aware resolver closures rather than the
    /// raw `CheckedContinuation`. The continuation's `T` is captured in `resume`,
    /// so callers pass `Any?` and a type mismatch surfaces as
    /// `BBChannelError.malformedResponse` instead of crashing on `as!`.
    struct PendingRequest {
        let resume: (Any?) -> Void
        let resumeError: (Error) -> Void
        let timeoutTask: Task<Void, Never>
    }
    var pendingRequests: [String: PendingRequest] = [:]

    private func asyncRequest<T: Decodable>(jsBuilder: (String) -> String) async throws -> T {
        guard pendingRequests.count < Self.maxPendingRequests else {
            throw BBChannelError.tooManyRequests
        }
        requestCounter += 1
        let requestId = "\(sessionId)_\(requestCounter)"

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            let timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(Self.requestTimeout * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    if let pending = self?.pendingRequests.removeValue(forKey: requestId) {
                        pending.resumeError(BBChannelError.timeout)
                    }
                }
            }
            pendingRequests[requestId] = PendingRequest(
                resume: { value in
                    // `value as? T` returns `.some(.none)` when value is nil and T
                    // is itself an Optional, so optional-returning queries (e.g.
                    // getPlayerState) handle nil correctly. For non-optional T,
                    // a nil value falls through to the error path.
                    if let typed = value as? T {
                        continuation.resume(returning: typed)
                    } else {
                        continuation.resume(throwing: BBChannelError.malformedResponse)
                    }
                },
                resumeError: { error in
                    continuation.resume(throwing: error)
                },
                timeoutTask: timeoutTask
            )
            evaluateJS(jsBuilder(requestId))
        }
    }

    /// Called by the Coordinator when a response message arrives.
    func resolveRequest(requestId: String, value: Any?) {
        guard let pending = pendingRequests.removeValue(forKey: requestId) else { return }
        pending.timeoutTask.cancel()
        pending.resume(value)
    }

    /// Called by the Coordinator when a response is malformed or otherwise unusable.
    func failRequest(requestId: String, error: Error) {
        guard let pending = pendingRequests.removeValue(forKey: requestId) else { return }
        pending.timeoutTask.cancel()
        pending.resumeError(error)
    }

    /// Clean up all pending requests (called on reload/unmount).
    func cleanupPendingRequests() {
        for (_, pending) in pendingRequests {
            pending.timeoutTask.cancel()
            pending.resumeError(BBChannelError.cancelled)
        }
        pendingRequests.removeAll()
    }

    func evaluateJS(_ js: String) {
        guard let coordinator = coordinator else {
            log.warning("ViewModel command dropped (no coordinator): \(js.prefix(80))")
            return
        }
        coordinator.evaluateJS(js)
    }

    func safeJSString(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
         .replacingOccurrences(of: "\0", with: "\\0")
         .replacingOccurrences(of: "'", with: "\\'")
         .replacingOccurrences(of: "\"", with: "\\\"")
         .replacingOccurrences(of: "`", with: "\\`")
         .replacingOccurrences(of: "\n", with: "\\n")
         .replacingOccurrences(of: "\r", with: "\\r")
         .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
         .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
         .replacingOccurrences(of: "</", with: "<\\/")
    }
}

/// Errors that can occur during async channel operations.
/// Mirrors `BBChannelError` in the Compose SDK.
public enum BBChannelError: Error, LocalizedError {
    case tooManyRequests
    case timeout
    case cancelled
    case malformedResponse

    public var errorDescription: String? {
        switch self {
        case .tooManyRequests: return "Too many pending requests (max \(BBChannelViewModel.maxPendingRequests))"
        case .timeout: return "Request timed out after \(BBChannelViewModel.requestTimeout)s"
        case .cancelled: return "Request cancelled"
        case .malformedResponse: return "Malformed response from WebView"
        }
    }
}
