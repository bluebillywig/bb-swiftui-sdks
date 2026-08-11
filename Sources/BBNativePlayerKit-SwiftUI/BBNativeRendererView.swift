import SwiftUI
import BBNativePlayerKit

/// A SwiftUI wrapper for ``BBNativeRendererView`` (outstream/ad renderer).
///
/// Use this for `/r/` (renderer) embed URLs that include an `appConfig` section.
/// For `/a/` (ad-unit) or `/p/` (playout) URLs, use ``BBNativePlayer`` instead.
///
/// ## Minimal usage (fire-and-forget, auto-cleanup)
/// ```swift
/// BBNativeRenderer(jsonUrl: "https://demo.bbvms.com/r/native_sdk_renderer.json")
///     .aspectRatio(16/9, contentMode: .fit)
/// ```
///
/// ## Full control
/// ```swift
/// struct RendererScreen: View {
///     @State private var rendererState = BBRendererState()
///
///     var body: some View {
///         BBNativeRenderer(
///             jsonUrl: "https://demo.bbvms.com/r/native_sdk_renderer.json",
///             state: rendererState
///         )
///         .aspectRatio(16/9, contentMode: .fit)
///         .onDisappear { rendererState.destroy() }
///     }
/// }
/// ```
///
/// - Important: When using the ``init(jsonUrl:options:state:)`` initializer, call ``BBRendererState/destroy()``
///   from `.onDisappear` to ensure timely cleanup. The convenience ``init(jsonUrl:options:)`` handles this automatically.
public struct BBNativeRenderer: View {
    private let jsonUrl: String
    private let options: BBPlayerOptions
    private let externalState: BBRendererState?
    @State private var ownedState = BBRendererState()

    /// Creates a self-managing renderer that cleans up automatically on disappear.
    public init(
        jsonUrl: String,
        options: BBPlayerOptions = BBPlayerOptions()
    ) {
        self.jsonUrl = jsonUrl
        self.options = options
        self.externalState = nil
    }

    /// Creates a renderer view with external state for full control.
    public init(
        jsonUrl: String,
        options: BBPlayerOptions = BBPlayerOptions(),
        state: BBRendererState
    ) {
        self.jsonUrl = jsonUrl
        self.options = options
        self.externalState = state
    }

    private var activeState: BBRendererState {
        externalState ?? ownedState
    }

    public var body: some View {
        RendererRepresentable(jsonUrl: jsonUrl, options: options, state: activeState)
            .onDisappear {
                if externalState == nil {
                    ownedState.destroy()
                }
            }
    }
}

// MARK: - UIViewControllerRepresentable bridge

private struct RendererRepresentable: UIViewControllerRepresentable {
    let jsonUrl: String
    let options: BBPlayerOptions
    let state: BBRendererState

    func makeCoordinator() -> Coordinator {
        Coordinator(state: state)
    }

    func makeUIViewController(context: Context) -> RendererHostController {
        let controller = RendererHostController()
        controller.coordinator = context.coordinator
        controller.state = state
        controller.jsonUrl = jsonUrl
        controller.options = options.toDict()
        return controller
    }

    func updateUIViewController(_ controller: RendererHostController, context: Context) {
        #if DEBUG
        if controller.jsonUrl != jsonUrl {
            assertionFailure("BBNativeRenderer: jsonUrl changed after creation. Destroy and recreate the view instead.")
        }
        #endif
    }

    class Coordinator {
        let rendererDelegateBridge: BBRendererDelegateBridge
        let playerDelegateBridge: BBRendererPlayerDelegateBridge

        init(state: BBRendererState) {
            self.rendererDelegateBridge = BBRendererDelegateBridge(state: state)
            self.playerDelegateBridge = BBRendererPlayerDelegateBridge(state: state)
        }
    }
}

// MARK: - Host view controller for the renderer

private class RendererHostController: UIViewController {
    var coordinator: RendererRepresentable.Coordinator?
    weak var state: BBRendererState?
    var jsonUrl: String?
    var options: [String: Any]?
    private var hasCreatedRenderer = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !hasCreatedRenderer, view.window != nil,
              view.bounds.width > 0, view.bounds.height > 0 else { return }
        createRenderer()
    }

    private func createRenderer() {
        guard let jsonUrl = jsonUrl,
              let coordinator = coordinator else {
            assertionFailure("BBNativeRenderer: createRenderer() called but required properties are nil")
            return
        }
        hasCreatedRenderer = true

        let rendererView = BBNativePlayerKit.BBNativeRenderer.createRendererView(
            uiViewController: self,
            frame: view.bounds,
            jsonUrl: jsonUrl,
            options: options
        )
        rendererView.delegate = coordinator.rendererDelegateBridge
        rendererView.playerViewDelegate = coordinator.playerDelegateBridge

        rendererView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rendererView)
        NSLayoutConstraint.activate([
            rendererView.topAnchor.constraint(equalTo: view.topAnchor),
            rendererView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            rendererView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            rendererView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        state?.rendererView = rendererView
    }
}
