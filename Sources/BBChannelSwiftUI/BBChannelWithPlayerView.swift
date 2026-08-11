#if canImport(BBNativePlayerKit) && canImport(BBNativePlayerKit_SwiftUI)
import SwiftUI
import BBNativePlayerKit
import BBNativePlayerKit_SwiftUI
import os.log

private let log = Logger(subsystem: "com.bluebillywig.bbchannel", category: "BBChannelWithPlayer")

/// Composite view combining a BB Channel WebView with a native inline player.
///
/// Equivalent to `BBChannelWithPlayer` in the React Native SDK.
///
/// Usage:
/// ```swift
/// @StateObject private var playerVM = BBChannelWithPlayerViewModel()
///
/// BBChannelWithPlayerView(
///     channelUrl: "https://demo.bbvms.com/ch/123.json",
///     viewModel: playerVM,
///     callbacks: BBChannelCallbacks(onReady: { print("Ready") })
/// )
/// ```
public struct BBChannelWithPlayerView: View {
    let channelUrl: String
    let options: BBChannelOptions
    let callbacks: BBChannelCallbacks
    let showBackArrow: Bool
    let playerAspectRatio: CGFloat

    @ObservedObject var viewModel: BBChannelWithPlayerViewModel

    public init(
        channelUrl: String,
        options: BBChannelOptions = BBChannelOptions(),
        viewModel: BBChannelWithPlayerViewModel,
        callbacks: BBChannelCallbacks = BBChannelCallbacks(),
        showBackArrow: Bool = true,
        playerAspectRatio: CGFloat = 16.0 / 9.0
    ) {
        self.channelUrl = channelUrl
        self.options = options
        self.viewModel = viewModel
        self.callbacks = callbacks
        self.showBackArrow = showBackArrow
        self.playerAspectRatio = playerAspectRatio
    }

    @State private var containerWidth: CGFloat = 0
    @State private var deferredHideTask: DispatchWorkItem?

    // Native player mode is always enabled in this composite view
    private var mergedOptions: BBChannelOptions {
        var opts = options
        opts.nativePlayerMode = true
        return opts
    }

    // MARK: - Body

    public var body: some View {
        VStack(spacing: 0) {
            backArrowHeader()
            inlinePlayerSection()
            channelWebView()
        }
        .background(
            GeometryReader { geo in
                Color.clear.onAppear { containerWidth = geo.size.width }
                    .onChange(of: geo.size.width) { containerWidth = $1 }
            }
        )
        .onDisappear {
            deferredHideTask?.cancel()
            viewModel.destroyPlayer()
        }
    }

    // MARK: - Channel WebView

    @ViewBuilder
    private func channelWebView() -> some View {
        BBChannelView(
            channelUrl: channelUrl,
            options: mergedOptions,
            viewModel: viewModel.channelVM,
            callbacks: wrapCallbacks()
        )
    }

    // MARK: - Back Arrow Header

    @ViewBuilder
    private func backArrowHeader() -> some View {
        if showBackArrow && viewModel.isPlayerVisible, let media = viewModel.currentMedia {
            let bgColor = Color(hex: media.backgroundColor ?? "#000")
            let bgImageUrl = media.blurredThumbnailUrl ?? media.thumbnailUrl
            let showBgImage = media.showThumbnailAsBackground == true && bgImageUrl != nil

            ZStack(alignment: .leading) {
                bgColor
                if showBgImage, let url = bgImageUrl, let imageUrl = URL(string: url) {
                    AsyncImage(url: imageUrl) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                            .blur(radius: 15).scaleEffect(1.05)
                    } placeholder: { EmptyView() }
                    .clipped()
                    Color.black.opacity(0.55)
                }
                Button(action: handleDetailPageBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
            }
            .frame(height: 28)
        }
    }

    // MARK: - Inline Player

    @ViewBuilder
    private func inlinePlayerSection() -> some View {
        if let media = viewModel.currentMedia {
            let isShown = viewModel.isPlayerVisible
            let computedHeight: CGFloat? = containerWidth > 0
                ? (containerWidth / playerAspectRatio).rounded()
                : nil

            BBNativePlayer(
                jsonUrl: media.jsonUrl,
                options: BBPlayerOptions(
                    autoPlay: media.autoplay ?? true
                ),
                state: viewModel.nativePlayerState
            )
            .frame(height: isShown ? computedHeight : 0)
            .clipped()
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .background(Color.black)
        }
    }

    // MARK: - Handlers

    private func handleMediaPlay(_ media: BBMediaInfo) {
        // Overview/season pages — skip, let web handle
        if media.playerBlockId == "overviewPage" { return }

        // Inline player placeholder taps → native modal player.
        // Track the modal in the VM so observers see currentMedia/isPlayerVisible
        // change for both inline and modal cases (matches Compose).
        if media.isInlinePlayer == true {
            viewModel.currentMedia = media
            viewModel.isModalPlayer = true
            viewModel.isPlayerVisible = true
            presentModalPlayer(media: media)
            return
        }

        let wasVisible = viewModel.isPlayerVisible
        let prevUrl = viewModel.currentMedia?.jsonUrl

        viewModel.currentMedia = media
        viewModel.isPlayerVisible = true
        viewModel.playerState = .loading

        // Reuse existing player: load new content without destroying.
        // Use entityId + entityType when available (matches RN loadWithContentIdAndType).
        if prevUrl != media.jsonUrl {
            let ctx = buildContext(media)
            let autoPlay = media.autoplay ?? true
            if let entityId = media.entityId {
                let entityType = (media.entityType ?? "mediaclip").lowercased()
                switch entityType {
                case "mediacliplist", "cliplist":
                    viewModel.nativePlayerState.loadClipList(id: entityId, autoPlay: autoPlay)
                case "project":
                    viewModel.nativePlayerState.loadProject(id: entityId, autoPlay: autoPlay)
                default:
                    viewModel.nativePlayerState.loadClip(id: entityId, autoPlay: autoPlay, context: ctx)
                }
            } else if let clipId = extractClipId(from: media.jsonUrl) {
                viewModel.nativePlayerState.loadClip(id: clipId, autoPlay: autoPlay, context: ctx)
            }
        } else if wasVisible {
            if media.autoplay != false {
                viewModel.nativePlayerState.play()
            }
        }
    }

    private func handleNavigationStateChange(_ state: BBNavigationState) {
        if viewModel.isPlayerVisible && state.pageType != .detailPage {
            // Defer hide: the WebView may briefly report a non-detailPage state
            // during detail-to-detail transitions. Cancel if detailPage arrives.
            deferredHideTask?.cancel()
            let task = DispatchWorkItem { [viewModel] in
                if viewModel.isPlayerVisible {
                    viewModel.hidePlayer()
                }
            }
            deferredHideTask = task
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: task)
        } else if state.pageType == .detailPage, deferredHideTask != nil {
            deferredHideTask?.cancel()
            deferredHideTask = nil
        }
    }

    private func handleDetailPageBack() {
        if viewModel.isPlayerVisible {
            viewModel.hidePlayer()
        }
        if viewModel.channelVM.canGoBack {
            viewModel.channelVM.goBack()
        } else {
            viewModel.channelVM.navigateTo("main")
        }
    }

    // MARK: - Helpers

    private func presentModalPlayer(media: BBMediaInfo) {
        guard let topVC = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow })?.rootViewController else { return }
        var vc = topVC
        while let presented = vc.presentedViewController { vc = presented }

        let opts: [String: Any] = [
            "autoPlay": media.autoplay ?? true,
            "showBackArrow": true,
        ]
        _ = BBNativePlayerKit.BBNativePlayer.createModalPlayerView(
            uiViewContoller: vc,
            jsonUrl: media.jsonUrl,
            options: opts
        )

        // The modal player has its own dismissal paths (back arrow, swipe-down),
        // and `.overFullScreen` doesn't fire `presentationControllerDidDismiss`.
        // Observe dismissal via a deinit-tracking associated object on the
        // presented VC: when the VC is released after dismissal, the observer's
        // deinit fires and we reset VM state. Captures viewModel weakly.
        if let presentedVC = vc.presentedViewController {
            let vm = viewModel
            let observer = ModalDismissObserver { [weak vm] in
                Task { @MainActor in
                    vm?.modalPlayerDidDismiss()
                }
            }
            objc_setAssociatedObject(
                presentedVC,
                &modalDismissObserverKey,
                observer,
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
        }
    }

    private func buildContext(_ media: BBMediaInfo) -> [String: Any]? {
        guard let collectionId = media.contextCollectionId else { return nil }
        var ctx: [String: Any] = [
            "contextCollectionType": media.contextCollectionType ?? "MediaClipList",
            "contextCollectionId": collectionId,
        ]
        if let t = media.contextEntityType { ctx["contextEntityType"] = t }
        if let id = media.contextEntityId { ctx["contextEntityId"] = id }
        if let idx = media.listIndex { ctx["listIndex"] = idx }
        return ctx
    }

    private func extractClipId(from jsonUrl: String) -> String? {
        guard let range = jsonUrl.range(of: "/c/") else { return nil }
        let after = jsonUrl[range.upperBound...]
        guard let dotRange = after.range(of: ".json") else { return nil }
        return String(after[..<dotRange.lowerBound])
    }

    /// Wrap user callbacks + inject our handlers
    private func wrapCallbacks() -> BBChannelCallbacks {
        var wrapped = callbacks
        let origOnMediaPlay = callbacks.onMediaPlay
        wrapped.onMediaPlay = { media in
            handleMediaPlay(media)
            origOnMediaPlay?(media)
        }
        let origOnNavChange = callbacks.onNavigationStateChange
        wrapped.onNavigationStateChange = { state in
            handleNavigationStateChange(state)
            origOnNavChange?(state)
        }
        return wrapped
    }
}

// MARK: - Modal dismissal observer

/// Tracks dismissal of the UIKit modal player by piggybacking on its lifecycle:
/// when the presented VC is released (after dismiss completes and no other strong
/// refs remain), this observer's deinit runs `onDismiss`. Stored as an associated
/// object on the presented VC so it stays alive for exactly that VC's lifetime.
private final class ModalDismissObserver {
    private let onDismiss: () -> Void
    init(onDismiss: @escaping () -> Void) { self.onDismiss = onDismiss }
    deinit { onDismiss() }
}

private var modalDismissObserverKey: UInt8 = 0

// MARK: - Color extension for hex parsing

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default: (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
#endif
