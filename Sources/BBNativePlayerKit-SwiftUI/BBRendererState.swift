import Foundation
import Observation
import os
import BBNativePlayerKit

/// Reactive state holder for ``BBNativeRendererView`` (outstream/ad renderer).
///
/// Create with `@State private var rendererState = BBRendererState()`.
///
/// - Important: Call ``destroy()`` from `.onDisappear` to ensure timely cleanup of SDK resources,
///   or use the convenience ``BBNativeRenderer/init(jsonUrl:options:)`` initializer for automatic lifecycle management.
@Observable
@MainActor
public class BBRendererState {
    public internal(set) var isReady: Bool = false
    public internal(set) var error: String?

    /// Whether an ad is currently playing. Updated via the renderer's player view delegate callbacks.
    public internal(set) var isAdPlaying: Bool = false

    @ObservationIgnored internal weak var rendererView: BBNativeRendererView?

    /// Bootstrap the renderer with a VAST ad configuration.
    ///
    /// Call this after the renderer is ready (observe ``isReady``). The config dictionary must contain
    /// a `"code"` key and at least one of `"vastUrl"` or `"vastXml"`.
    /// If called before the renderer is ready or after it has been destroyed, the call is ignored and an error is logged.
    ///
    /// - Parameters:
    ///   - config: Dictionary with keys `"code"`, `"vastUrl"` and/or `"vastXml"`, and optionally `"vastSubtype"`.
    ///   - playoutOverrides: Optional overrides for playout settings.
    public func bootstrap(config: [String: String], playoutOverrides: [String: Any]? = nil) {
        guard isReady, let rendererView else {
            os_log("BBRendererState.bootstrap() called but renderer is not ready or already destroyed", type: .error)
            error = "Renderer is not ready. Wait for isReady before calling bootstrap(), or the renderer has been destroyed."
            return
        }
        rendererView.bootstrap(config: config, playoutOverrides: playoutOverrides)
    }

    /// Destroy the renderer and release resources.
    public func destroy() {
        rendererView?.destroy()
        rendererView = nil
        isReady = false
        isAdPlaying = false
        error = nil
    }

    public init() {}
}

// MARK: - Delegate bridges

internal class BBRendererDelegateBridge: NSObject, BBNativeRendererViewDelegate {
    nonisolated(unsafe) weak var state: BBRendererState?

    nonisolated init(state: BBRendererState) {
        self.state = state
    }

    func bbNativeRendererView(rendererView: BBNativeRendererView, didSetupWithJsonUrl url: String?) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.isReady = true
        }
    }

    func bbNativeRendererView(rendererView: BBNativeRendererView, didFailWithError error: String?) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.error = error
        }
    }
}

internal class BBRendererPlayerDelegateBridge: NSObject, BBNativePlayerViewDelegate {
    nonisolated(unsafe) weak var state: BBRendererState?

    nonisolated init(state: BBRendererState) {
        self.state = state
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
