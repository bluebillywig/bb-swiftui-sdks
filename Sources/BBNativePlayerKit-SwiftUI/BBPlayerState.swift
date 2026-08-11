import Foundation
import Observation
import BBNativePlayerKit
import bbnativeshared
import GoogleCast

/// The `State` enum from `bbnativeshared`, aliased to avoid conflict with `SwiftUI.State`.
public typealias PlayerState = bbnativeshared.State

/// Reactive state holder that bridges ``BBNativePlayerViewDelegate`` callbacks to SwiftUI state.
///
/// Observe any property in a SwiftUI view to trigger automatic updates (per-property tracking via `@Observable`).
/// Use the imperative control methods (``play()``, ``pause()``, ``seek(to:)``, etc.) to control the player.
///
/// Create with `@State private var playerState = BBPlayerState()`.
///
/// - Important: Call ``destroy()`` from `.onDisappear` to ensure timely cleanup of SDK resources,
///   or use the convenience ``BBNativePlayer/init(jsonUrl:options:)`` initializer for automatic lifecycle management.
@Observable
@MainActor
public class BBPlayerState {
    // MARK: - Playback state

    public internal(set) var phase: Phase?
    public internal(set) var playerState: PlayerState?
    public internal(set) var isPlaying: Bool = false
    public internal(set) var duration: Double = 0.0
    public internal(set) var volume: Double = 1.0
    /// Whether the player is muted.
    ///
    /// - Note: This value is only updated when ``setMuted(_:)`` is called from Swift code.
    ///   The underlying SDK does not provide a mute-change callback, so changes made via the
    ///   player's own skin controls will not be reflected here.
    public internal(set) var isMuted: Bool = false
    public internal(set) var isFullscreen: Bool = false
    public internal(set) var isCollapsed: Bool = false
    public internal(set) var mode: String?

    // MARK: - Content metadata

    public internal(set) var clipData: MediaClip?
    public internal(set) var projectData: Project?

    // MARK: - Setup state

    public internal(set) var isReady: Bool = false
    public internal(set) var jsonUrl: String?

    /// Whether the player is currently casting to a Chromecast device.
    public var isCasting: Bool {
        playerView?.player.isCasting ?? false
    }

    // MARK: - Error state

    public internal(set) var error: String?

    // MARK: - Ad state

    public internal(set) var isAdPlaying: Bool = false

    // MARK: - Current time

    /// Current playback position in seconds. Updated on seek, clip load, and playback end.
    public internal(set) var currentTime: Double = 0.0

    // MARK: - Internal

    @ObservationIgnored internal weak var playerView: BBNativePlayerView?
    @ObservationIgnored internal weak var containerView: UIView?
    @ObservationIgnored internal var castButton: GCKUICastButton?

    // MARK: - Imperative controls

    /// Start or resume playback.
    public func play() { playerView?.player.play() }

    /// Pause playback.
    public func pause() { playerView?.player.pause() }

    /// Seek to the given absolute position in seconds.
    public func seek(to seconds: Double) {
        playerView?.player.seek(offsetInSeconds: NSNumber(value: seconds))
    }

    /// Seek relative to the current position (e.g. +10.0 or -10.0 seconds).
    public func seekRelative(_ offsetInSeconds: Double) {
        playerView?.player.seekRelative(offsetInSeconds: NSNumber(value: offsetInSeconds))
    }

    /// Set the playback volume (0.0 to 1.0).
    public func setVolume(_ volume: Double) {
        playerView?.player.setVolume(volume: volume)
    }

    /// Set the muted state.
    public func setMuted(_ muted: Bool) {
        guard let playerView else { return }
        isMuted = muted
        playerView.player.setMuted(muted: muted)
    }

    /// Enter fullscreen mode.
    public func enterFullScreen() { playerView?.player.enterFullScreen() }

    /// Exit fullscreen mode.
    public func exitFullScreen() { playerView?.player.exitFullScreen() }

    /// Load a clip by ID.
    public func loadClip(id clipId: String, autoPlay: Bool = true, seekTo: Double? = nil, context: [String: Any]? = nil) {
        playerView?.player.loadWithClipId(
            clipId: clipId,
            autoPlay: autoPlay,
            seekTo: seekTo.map { NSNumber(value: $0) },
            context: context
        )
    }

    /// Load a project by ID.
    public func loadProject(id projectId: String, autoPlay: Bool = true) {
        playerView?.player.loadWithProjectId(projectId: projectId, autoPlay: autoPlay)
    }

    /// Load a clip list by ID.
    public func loadClipList(id clipListId: String, autoPlay: Bool = true) {
        playerView?.player.loadWithClipListId(clipListId: clipListId, autoPlay: autoPlay)
    }

    /// Show the Google Cast device picker.
    ///
    /// The Google Cast SDK is initialized automatically on first use via the SDK's `ChromeCastHelper`.
    public func showCastPicker() {
        if castButton == nil, let container = containerView {
            if let btn = ChromeCastHelper.shared.createChromeCastButton(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1)) {
                btn.alpha = 0.0
                btn.isUserInteractionEnabled = false
                container.addSubview(btn)
                castButton = btn
            }
        }
        guard let castButton = castButton else { return }
        DispatchQueue.main.async {
            castButton.sendActions(for: .touchUpInside)
        }
    }

    /// Set Cast routing mode. `"auto"` for native channel SDKs.
    public func setCastMode(_ mode: String?) {
        playerView?.setCastMode(mode)
    }

    /// Detect and resume an existing Cast session.
    public func resumeCastSession() {
        playerView?.resumeCastSession()
    }

    /// End the current Cast session and stop playback on the Cast device.
    public func endCastSession() {
        playerView?.endCastSession()
    }

    /// Collapse the player (outstream).
    public func collapse() {
        guard let playerView else { return }
        isCollapsed = true
        playerView.player.collapse()
    }

    /// Expand the player (outstream).
    public func expand() {
        guard let playerView else { return }
        isCollapsed = false
        playerView.player.expand()
    }

    /// Cancel auto-play next.
    public func autoPlayNextCancel() { playerView?.player.autoPlayNextCancel() }

    /// Unload current media without destroying the player (for reuse).
    public func unload() { playerView?.player.unload() }

    /// Destroy the player and release resources.
    public func destroy() {
        castButton?.removeFromSuperview()
        castButton = nil
        playerView?.destroy()
        playerView = nil
        containerView = nil

        isPlaying = false
        isReady = false
        isAdPlaying = false
        isFullscreen = false
        isCollapsed = false
        duration = 0.0
        volume = 1.0
        isMuted = false
        mode = nil
        phase = nil
        playerState = nil
        clipData = nil
        projectData = nil
        jsonUrl = nil
        error = nil
        currentTime = 0.0
    }

    public init() {}

    // MARK: - Internal event handlers

    internal func handlePlaying() {
        isPlaying = true
    }

    internal func handlePause() {
        isPlaying = false
    }

    internal func handleEnded() {
        if duration > 0 { currentTime = duration }
        isPlaying = false
    }

    internal func handleSeeked(_ offset: Double) {
        currentTime = offset
    }

    internal func handleClipLoaded(_ data: MediaClip) {
        currentTime = 0.0
        clipData = data
    }
}

// MARK: - Delegate bridge

internal class BBPlayerDelegateBridge: NSObject, BBNativePlayerViewDelegate {
    nonisolated(unsafe) weak var state: BBPlayerState?

    nonisolated init(state: BBPlayerState) {
        self.state = state
    }

    func bbNativePlayerView(playerView: BBNativePlayerView, didSetupWithJsonUrl url: String?) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.jsonUrl = url
            self?.state?.isReady = true
        }
    }

    func bbNativePlayerView(playerView: BBNativePlayerView, didFailWithError error: String?) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.error = error
        }
    }

    // Required by BBNativePlayerViewDelegate protocol
    func bbNativePlayerView(didTriggerApiReady playerView: BBNativePlayerView) {}

    func bbNativePlayerView(didTriggerPlaying playerView: BBNativePlayerView) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.handlePlaying()
        }
    }

    func bbNativePlayerView(didTriggerPause playerView: BBNativePlayerView) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.handlePause()
        }
    }

    // Required by BBNativePlayerViewDelegate protocol
    func bbNativePlayerView(didTriggerPlay playerView: BBNativePlayerView) {}

    func bbNativePlayerView(didTriggerEnded playerView: BBNativePlayerView) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.handleEnded()
        }
    }

    // Required by BBNativePlayerViewDelegate protocol
    func bbNativePlayerView(didTriggerSeeking playerView: BBNativePlayerView) {}

    func bbNativePlayerView(playerView: BBNativePlayerView, didTriggerSeeked seekOffset: Double) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.handleSeeked(seekOffset)
        }
    }

    func bbNativePlayerView(playerView: BBNativePlayerView, didTriggerPhaseChange phase: Phase?) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.phase = phase
        }
    }

    func bbNativePlayerView(playerView: BBNativePlayerView, didTriggerStateChange state: bbnativeshared.State?) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.playerState = state
        }
    }

    func bbNativePlayerView(playerView: BBNativePlayerView, didTriggerDurationChange duration: Double) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.duration = duration
        }
    }

    func bbNativePlayerView(playerView: BBNativePlayerView, didTriggerVolumeChange volume: Double) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.volume = volume
        }
    }

    func bbNativePlayerView(didTriggerFullscreen playerView: BBNativePlayerView) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.isFullscreen = true
        }
    }

    func bbNativePlayerView(didTriggerRetractFullscreen playerView: BBNativePlayerView) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.isFullscreen = false
        }
    }

    func bbNativePlayerView(playerView: BBNativePlayerView, didTriggerMediaClipLoaded data: MediaClip) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.handleClipLoaded(data)
        }
    }

    func bbNativePlayerView(playerView: BBNativePlayerView, didTriggerProjectLoaded data: Project) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.projectData = data
        }
    }

    func bbNativePlayerView(playerView: BBNativePlayerView, didTriggerModeChange mode: String?) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.mode = mode
        }
    }

    func bbNativePlayerView(didRequestCollapse playerView: BBNativePlayerView) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.isCollapsed = true
        }
    }

    func bbNativePlayerView(didRequestExpand playerView: BBNativePlayerView) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.isCollapsed = false
        }
    }

    func bbNativePlayerView(didTriggerAdStarted playerView: BBNativePlayerView) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.isAdPlaying = true
        }
    }

    func bbNativePlayerView(didTriggerAdFinished playerView: BBNativePlayerView) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.isAdPlaying = false
        }
    }

    func bbNativePlayerView(didTriggerAllAdsCompleted playerView: BBNativePlayerView) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.isAdPlaying = false
        }
    }
}
