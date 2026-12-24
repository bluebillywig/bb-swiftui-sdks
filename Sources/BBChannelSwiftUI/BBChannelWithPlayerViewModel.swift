import SwiftUI
import BBNativePlayerKit_SwiftUI
import os.log

private let log = Logger(subsystem: "com.bluebillywig.bbchannel", category: "BBChannelWithPlayer")

/// State holder for BBChannelWithPlayerView.
///
/// Equivalent to `BBChannelWithPlayerRef` in the React Native SDK.
/// Exposes both the channel VM (for navigation/player control) and native player state.
@MainActor
public class BBChannelWithPlayerViewModel: ObservableObject {
    /// The underlying channel ViewModel (navigation, auth, player control)
    @Published public var channelVM = BBChannelViewModel()

    /// Native player state. Replaced by a new instance on every JWT rebuild of the
    /// inline player, so don't hold on to it or to its publishers: observe
    /// `$nativePlayerState`, or read it from the view model each time.
    @Published public internal(set) var nativePlayerState = BBPlayerState()

    /// Whether the inline native player is currently visible
    @Published public var isPlayerVisible = false

    /// Whether the current player is presented as a modal overlay (UIKit modal,
    /// driven by `presentModalPlayer`). Mirrors `isModalPlayer` in the Compose SDK.
    @Published public var isModalPlayer = false

    /// Current media info for the playing content
    @Published public var currentMedia: BBMediaInfo?

    /// Media the inline player was last asked to play. Unlike `currentMedia` it is not
    /// replaced by a modal play, so the inline player survives a modal (hidden, paused).
    /// nil once the inline player is destroyed.
    @Published var inlineMedia: BBMediaInfo?

    /// Player lifecycle state
    @Published public var playerState: BBChannelPlayerState = .idle

    public init() {}

    // MARK: - Public API

    /// Dismiss and destroy the native player
    public func dismissNativePlayer() {
        nativePlayerState.pause()
        nativePlayerState.destroy()
        isPlayerVisible = false
        currentMedia = nil
        inlineMedia = nil
        playerState = .idle
    }

    /// Hide player without destroying (for reuse on next detail page).
    /// Skips unload when casting — Cast playback should continue when navigating back (matches RN).
    public func hidePlayer() {
        if !nativePlayerState.isCasting {
            nativePlayerState.unload()
        }
        isPlayerVisible = false
        playerState = .idle
    }

    /// Called by `BBChannelWithPlayerView` when the UIKit modal player is dismissed.
    /// Resets the modal-related state so consumers observing the VM see the modal go away.
    public func modalPlayerDidDismiss() {
        // The modal VC can be released after an inline play already took over — don't
        // wipe that inline player's state.
        guard isModalPlayer else { return }
        isModalPlayer = false
        isPlayerVisible = false
        currentMedia = nil
        playerState = .idle
    }

    /// Destroy player and release resources
    func destroyPlayer() {
        nativePlayerState.pause()
        nativePlayerState.destroy()
        isPlayerVisible = false
        currentMedia = nil
        inlineMedia = nil
        playerState = .idle
    }
}
