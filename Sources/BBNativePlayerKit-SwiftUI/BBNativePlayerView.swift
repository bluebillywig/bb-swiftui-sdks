import SwiftUI
import BBNativePlayerKit

/// A SwiftUI wrapper for ``BBNativePlayerView``.
///
/// Embeds the Blue Billywig native video player in a SwiftUI layout.
/// Observe the player's reactive state via ``BBPlayerState`` and control it with its methods.
///
/// ## Minimal usage (fire-and-forget, auto-cleanup)
/// ```swift
/// BBNativePlayer(jsonUrl: "https://demo.bbvms.com/p/default/c/4256635.json")
///     .aspectRatio(16/9, contentMode: .fit)
/// ```
///
/// ## Full control
/// ```swift
/// struct VideoScreen: View {
///     @State private var playerState = BBPlayerState()
///
///     var body: some View {
///         BBNativePlayer(
///             jsonUrl: "https://demo.bbvms.com/p/default/c/4256635.json",
///             state: playerState
///         )
///         .aspectRatio(16/9, contentMode: .fit)
///         .onDisappear { playerState.destroy() }
///     }
/// }
/// ```
///
/// - Important: The `jsonUrl` is only read when the view first appears. To switch content
///   after the player is initialized, use the load methods on ``BBPlayerState`` (e.g. ``BBPlayerState/loadClip(id:autoPlay:seekTo:context:)``).
/// - Important: When using the ``init(jsonUrl:options:state:)`` initializer, call ``BBPlayerState/destroy()``
///   from `.onDisappear` to ensure timely cleanup. The convenience ``init(jsonUrl:options:)`` handles this automatically.
public struct BBNativePlayer: View {
    private let jsonUrl: String
    private let options: BBPlayerOptions
    private let externalState: BBPlayerState?
    @State private var ownedState = BBPlayerState()

    /// Creates a self-managing player that cleans up automatically on disappear.
    ///
    /// Use this when you don't need to observe or control the player programmatically.
    public init(
        jsonUrl: String,
        options: BBPlayerOptions = BBPlayerOptions()
    ) {
        self.jsonUrl = jsonUrl
        self.options = options
        self.externalState = nil
    }

    /// Creates a player view with external state for full control.
    ///
    /// - Parameters:
    ///   - jsonUrl: The JSON embed URL for the player configuration.
    ///   - options: Type-safe player options. Defaults to empty (uses playout defaults).
    ///   - state: Reactive state holder. Create with `@State private var state = BBPlayerState()`.
    public init(
        jsonUrl: String,
        options: BBPlayerOptions = BBPlayerOptions(),
        state: BBPlayerState
    ) {
        self.jsonUrl = jsonUrl
        self.options = options
        self.externalState = state
    }

    private var activeState: BBPlayerState {
        externalState ?? ownedState
    }

    public var body: some View {
        PlayerRepresentable(jsonUrl: jsonUrl, options: options, state: activeState)
            .onDisappear {
                if externalState == nil {
                    ownedState.destroy()
                }
            }
    }
}

// MARK: - UIViewControllerRepresentable bridge

/// Uses UIViewControllerRepresentable (not UIViewRepresentable) so the SDK's internal
/// view controller hierarchy has a proper parent VC for modal presentations (fullscreen, consent forms).
private struct PlayerRepresentable: UIViewControllerRepresentable {
    let jsonUrl: String
    let options: BBPlayerOptions
    let state: BBPlayerState

    func makeCoordinator() -> Coordinator {
        Coordinator(state: state)
    }

    func makeUIViewController(context: Context) -> PlayerHostController {
        let controller = PlayerHostController()
        controller.coordinator = context.coordinator
        controller.jsonUrl = jsonUrl
        controller.options = options.toDict()
        controller.state = state
        return controller
    }

    func updateUIViewController(_ controller: PlayerHostController, context: Context) {
        #if DEBUG
        if controller.jsonUrl != jsonUrl {
            assertionFailure("BBNativePlayer: jsonUrl changed after creation. Use playerState.loadClip(id:) to switch content.")
        }
        #endif
    }

    class Coordinator {
        let delegateBridge: BBPlayerDelegateBridge

        init(state: BBPlayerState) {
            self.delegateBridge = BBPlayerDelegateBridge(state: state)
        }
    }
}

// MARK: - Host view controller for the player

/// A plain UIViewController that hosts the SDK's BBNativePlayerView.
/// Being a real VC in the hierarchy ensures the SDK's internal child VCs
/// can present modals (fullscreen, consent forms) correctly.
///
/// Sets `castMode=auto` for native channel SDK use (auto-detect Cast session,
/// no dialog). Standalone customers who need the dialog flow should use
/// `BBNativePlayerView` directly instead of the SwiftUI wrapper.
private class PlayerHostController: UIViewController {
    var coordinator: PlayerRepresentable.Coordinator?
    var jsonUrl: String?
    var options: [String: Any]?
    weak var state: BBPlayerState?
    private var hasCreatedPlayer = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !hasCreatedPlayer, view.window != nil,
              view.bounds.width > 0, view.bounds.height > 0 else { return }
        createPlayer()
    }

    private func createPlayer() {
        guard let jsonUrl = jsonUrl,
              let coordinator = coordinator,
              let state = state else {
            assertionFailure("BBNativePlayer: createPlayer() called but required properties are nil")
            return
        }
        hasCreatedPlayer = true

        let playerView = BBNativePlayerKit.BBNativePlayer.createPlayerView(
            uiViewController: self,
            frame: view.bounds,
            jsonUrl: jsonUrl,
            options: options
        )
        playerView.delegate = coordinator.delegateBridge
        playerView.useFullscreenWindow = true

        playerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(playerView)
        NSLayoutConstraint.activate([
            playerView.topAnchor.constraint(equalTo: view.topAnchor),
            playerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            playerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            playerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        state.playerView = playerView
        state.containerView = view

        // Auto-cast: detect session and route playback directly.
        playerView.setCastMode("auto")
        playerView.resumeCastSession()
    }
}
