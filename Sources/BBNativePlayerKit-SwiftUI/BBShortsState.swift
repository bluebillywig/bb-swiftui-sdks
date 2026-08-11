import Foundation
import Observation
import BBNativePlayerKit

/// Reactive state holder for ``BBNativeShortsView``.
///
/// Create with `@State private var shortsState = BBShortsState()`.
///
/// - Important: Call ``destroy()`` from `.onDisappear` to ensure timely cleanup of SDK resources,
///   or use the convenience ``BBNativeShorts/init(jsonUrl:options:)`` initializer for automatic lifecycle management.
@Observable
@MainActor
public class BBShortsState {
    public internal(set) var isReady: Bool = false
    public internal(set) var error: String?

    @ObservationIgnored internal weak var shortsView: BBNativeShortsView?

    /// Destroy the Shorts view and release resources.
    public func destroy() {
        shortsView?.destroy()
        shortsView = nil
        isReady = false
        error = nil
    }

    public init() {}
}

// MARK: - Delegate bridge

internal class BBShortsDelegateBridge: NSObject, BBNativeShortsViewDelegate {
    nonisolated(unsafe) weak var state: BBShortsState?

    nonisolated init(state: BBShortsState) {
        self.state = state
    }

    func bbNativeShortsView(shortsView: BBNativeShortsView, didSetupWithJsonUrl url: String?) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.isReady = true
        }
    }

    func bbNativeShortsView(shortsView: BBNativeShortsView, didFailWithError error: String?) {
        DispatchQueue.main.async { [weak self] in
            self?.state?.error = error
        }
    }
}
