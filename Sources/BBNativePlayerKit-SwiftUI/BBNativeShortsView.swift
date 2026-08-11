import SwiftUI
import BBNativePlayerKit

/// A SwiftUI wrapper for ``BBNativeShortsView``.
///
/// Embeds the Blue Billywig Shorts experience in a SwiftUI layout.
///
/// ## Minimal usage (fire-and-forget, auto-cleanup)
/// ```swift
/// BBNativeShorts(
///     jsonUrl: "https://demo.bbvms.com/sh/1.json",
///     options: BBShortsOptions(displayFormat: "full")
/// )
/// ```
///
/// ## Full control
/// ```swift
/// struct ShortsScreen: View {
///     @State private var shortsState = BBShortsState()
///
///     var body: some View {
///         BBNativeShorts(
///             jsonUrl: "https://demo.bbvms.com/sh/1.json",
///             options: BBShortsOptions(displayFormat: "full"),
///             state: shortsState
///         )
///         .onDisappear { shortsState.destroy() }
///     }
/// }
/// ```
///
/// - Important: When using the ``init(jsonUrl:options:state:)`` initializer, call ``BBShortsState/destroy()``
///   from `.onDisappear` to ensure timely cleanup. The convenience ``init(jsonUrl:options:)`` handles this automatically.
public struct BBNativeShorts: View {
    private let jsonUrl: String
    private let options: BBShortsOptions
    private let externalState: BBShortsState?
    @State private var ownedState = BBShortsState()

    /// Creates a self-managing Shorts view that cleans up automatically on disappear.
    public init(
        jsonUrl: String,
        options: BBShortsOptions = BBShortsOptions()
    ) {
        self.jsonUrl = jsonUrl
        self.options = options
        self.externalState = nil
    }

    /// Creates a Shorts view with external state for full control.
    public init(
        jsonUrl: String,
        options: BBShortsOptions = BBShortsOptions(),
        state: BBShortsState
    ) {
        self.jsonUrl = jsonUrl
        self.options = options
        self.externalState = state
    }

    private var activeState: BBShortsState {
        externalState ?? ownedState
    }

    public var body: some View {
        ShortsRepresentable(jsonUrl: jsonUrl, options: options, state: activeState)
            .onDisappear {
                if externalState == nil {
                    ownedState.destroy()
                }
            }
    }
}

// MARK: - UIViewControllerRepresentable bridge

private struct ShortsRepresentable: UIViewControllerRepresentable {
    let jsonUrl: String
    let options: BBShortsOptions
    let state: BBShortsState

    func makeCoordinator() -> Coordinator {
        Coordinator(state: state)
    }

    func makeUIViewController(context: Context) -> ShortsHostController {
        let controller = ShortsHostController()
        controller.coordinator = context.coordinator
        controller.jsonUrl = jsonUrl
        controller.options = options.toDict()
        controller.state = state
        return controller
    }

    func updateUIViewController(_ controller: ShortsHostController, context: Context) {
        #if DEBUG
        if controller.jsonUrl != jsonUrl {
            assertionFailure("BBNativeShorts: jsonUrl changed after creation. Destroy and recreate the view instead.")
        }
        #endif
    }

    class Coordinator {
        let delegateBridge: BBShortsDelegateBridge

        init(state: BBShortsState) {
            self.delegateBridge = BBShortsDelegateBridge(state: state)
        }
    }
}

// MARK: - Host view controller for Shorts

private class ShortsHostController: UIViewController {
    var coordinator: ShortsRepresentable.Coordinator?
    var jsonUrl: String?
    var options: [String: Any]?
    weak var state: BBShortsState?
    private var hasCreatedShorts = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !hasCreatedShorts, view.window != nil,
              view.bounds.width > 0, view.bounds.height > 0 else { return }
        createShorts()
    }

    private func createShorts() {
        guard let jsonUrl = jsonUrl,
              let coordinator = coordinator,
              let state = state else {
            assertionFailure("BBNativeShorts: createShorts() called but required properties are nil")
            return
        }
        hasCreatedShorts = true

        let shortsView = BBNativePlayerKit.BBNativeShorts.createShortsView(
            uiViewController: self,
            frame: view.bounds,
            jsonUrl: jsonUrl,
            options: options
        )
        shortsView.delegate = coordinator.delegateBridge

        shortsView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(shortsView)
        NSLayoutConstraint.activate([
            shortsView.topAnchor.constraint(equalTo: view.topAnchor),
            shortsView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            shortsView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            shortsView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        state.shortsView = shortsView
    }
}
