import SwiftUI
import BBNativePlayerKit
import BBNativePlayerKit_SwiftUI
import os.log

private let log = Logger(subsystem: "com.bluebillywig.bbchannel", category: "BBChannelWithPlayer")

/// Only a resolved detail-page play (`playerBlockId == "detailPage"`) opts in to
/// Continue Watching. Main-page Player-block plays (`playerBlockId == "player"`)
/// and overview/season carousel plays stay out so they don't poison the resume
/// pool. Mirrors web's `inDetailPage` gate.
internal func shouldEnableContinueWatching(_ media: BBMediaInfo) -> Bool {
    // isInlinePlayer is NOT a gate term: it marks the main-page Player-block
    // placeholder tap, and presentModalPlayer is reachable only through it — so
    // including it made this predicate constantly true on the modal path (#19145 C1).
    if media.playerBlockId == "detailPage" { return true }
    return false
}

/// How the inline player loads a media item (matches RN loadWithContentIdAndType).
internal enum InlineLoad: Equatable {
    case clip(String)
    case clipList(String)
    case project(String)
    case none
}

internal func inlineLoad(for media: BBMediaInfo) -> InlineLoad {
    guard let entityId = media.entityId else {
        return extractClipId(from: media.jsonUrl).map(InlineLoad.clip) ?? .none
    }
    switch (media.entityType ?? "mediaclip").lowercased() {
    case "mediacliplist", "cliplist": return .clipList(entityId)
    case "project": return .project(entityId)
    default: return .clip(entityId)
    }
}

internal func extractClipId(from jsonUrl: String) -> String? {
    guard let range = jsonUrl.range(of: "/c/") else { return nil }
    let after = jsonUrl[range.upperBound...]
    guard let dotRange = after.range(of: ".json") else { return nil }
    return String(after[..<dotRange.lowerBound])
}

/// The player loaded a clip other than the one the channel requested, i.e. it auto-advanced.
/// Same check as RN/Flutter (`!requested.includes('/c/<id>.json')`).
internal func isAutoAdvancedClip(requestedJsonUrl: String, loadedClipId: String) -> Bool {
    !requestedJsonUrl.contains("/c/\(loadedClipId).json")
}

/// Whether an inline play must (re)load content instead of resuming the current player.
internal func shouldLoadOnPlay(
    prevUrl: String?,
    newUrl: String,
    wasVisible: Bool,
    isCasting: Bool,
    loadedClipId: String?
) -> Bool {
    if prevUrl != newUrl { return true }
    // Same clip URL, but the player has since auto-advanced to another clip.
    if newUrl.contains("/c/"), let loadedClipId,
       isAutoAdvancedClip(requestedJsonUrl: newUrl, loadedClipId: loadedClipId) {
        return true
    }
    // Same content, player hidden: hidePlayer() unloaded it — unless casting, where the
    // cast session keeps playing it.
    return !wasVisible && !isCasting
}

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
    /// Bumped to rebuild the inline player (`rebuildPlayer`, JWT passthrough).
    @State private var playerGeneration = 0
    /// The token the current (or, with no player yet, the next) player generation is
    /// built with. Changed by a rebuild, or recorded while no player is mounted; the
    /// native player reads its jsonUrl and options once, at creation.
    @State private var playerJwt: String? = nil
    /// The inline player reported an error (embed_failed, an expired token…) and
    /// hasn't played since. Set/cleared by `PlayerFailureObserver`, reset by a rebuild.
    /// Not `BBPlayerState.error` itself: that is only cleared by `destroy()`, so a
    /// recovered player would still count as failed.
    @State private var playerFailed = false

    /// Runtime token (`channelVM.setJwt`) wins over `options.jwt`; `setJwt(nil)` clears it.
    private var jwt: String? {
        viewModel.channelVM.playerJwt(fallback: options.jwt)
    }

    // Native player mode is always enabled in this composite view. The channel HTML
    // carries the effective token (a runtime setJwt included) whenever it is
    // generated; BBChannelView loads it once, so a later change doesn't reload it.
    private var mergedOptions: BBChannelOptions {
        var opts = options
        opts.jwt = jwt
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
        // clipData observation stays on parent — it fires infrequently (only on clip change)
        // and doesn't cause the re-render cascade that continuous state props do.
        .onChange(of: viewModel.nativePlayerState.clipData?.id) { oldId, newId in
            // Only an auto-advance (player loaded a clip the channel didn't request) updates
            // the detail page — matches RN/Flutter. The requested clip is already shown.
            guard let id = newId, id != oldId,
                  let requested = viewModel.inlineMedia?.jsonUrl,
                  isAutoAdvancedClip(requestedJsonUrl: requested, loadedClipId: id) else { return }
            viewModel.channelVM.updateDetailPageEntity(id)
            // Keep the VM's currentMedia title in step for observers.
            viewModel.currentMedia?.title = viewModel.nativePlayerState.clipData?.title
        }
        // Stable publisher (subscribed once); the token is already set when it fires.
        .onReceive(viewModel.channelVM.$runtimeJwtChanges) { _ in syncPlayerJwt(jwt) }
        .onChange(of: options.jwt) { _, _ in syncPlayerJwt(jwt) }
    }

    /// A token change rebuilds a shown player only if it was built without a token
    /// (login after mount) or failed, and isn't casting; otherwise the token is stale
    /// until the next clip switch or reopen (see `BBNativePlayerJwt.decideTokenChange`).
    /// The inline player is rendered whenever `inlineMedia` is set, also behind the
    /// modal, where it counts as not shown.
    private func syncPlayerJwt(_ newJwt: String?) {
        let shown = viewModel.isPlayerVisible && !viewModel.isModalPlayer
        let action = BBNativePlayerJwt.decideTokenChange(
            jwt: newJwt,
            playerJwt: playerJwt,
            playerMounted: viewModel.inlineMedia != nil,
            playerShown: shown,
            playerFailed: shown && playerFailed,
            isCasting: viewModel.nativePlayerState.isCasting
        )
        switch action {
        case .record: playerJwt = newJwt
        case .rebuildNow: rebuildPlayer(newJwt)
        case .noAction, .deferRebuild: break
        }
    }

    /// Tear the inline player down and create a new one built with `token`.
    /// Each generation gets a fresh `BBPlayerState` (like Compose), so the old
    /// player's teardown can't touch the state the new player binds to.
    private func rebuildPlayer(_ token: String?) {
        viewModel.nativePlayerState.destroy()
        viewModel.nativePlayerState = BBPlayerState()
        playerJwt = token
        playerFailed = false
        playerGeneration += 1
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
        if showBackArrow && viewModel.isPlayerVisible && !viewModel.isModalPlayer, let media = viewModel.currentMedia {
            let bgColor = Color(hex: media.backgroundColor ?? "#000")
            let bgImageUrl = media.blurredThumbnailUrl ?? media.thumbnailUrl
            let showBgImage = media.showThumbnailAsBackground == true && bgImageUrl != nil

            // RN: flexDirection:'row', alignItems:'center', paddingHorizontal:16, paddingVertical:12.
            // The padding sits inside the button so the whole 64x48pt corner is the tap target.
            HStack {
                Button(action: handleDetailPageBack) {
                    BackArrowShape()
                        .fill(Color(hex: media.textColor ?? "#fff"))
                        .frame(width: 24, height: 16)
                        .padding(4)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Back")
                Spacer()
            }
            .background {
                ZStack {
                    bgColor
                    if showBgImage, let url = bgImageUrl, let imageUrl = URL(string: url) {
                        AsyncImage(url: imageUrl) { image in
                            image.resizable().aspectRatio(contentMode: .fill)
                                .blur(radius: 15).scaleEffect(1.05)
                        } placeholder: { EmptyView() }
                        .clipped()
                        Color.black.opacity(0.55)
                    }
                }
            }
        }
    }

    // MARK: - Inline Player

    @ViewBuilder
    private func inlinePlayerSection() -> some View {
        // Driven by inlineMedia, not currentMedia: a modal play updates currentMedia but must
        // neither create an inline player nor tear down the existing one (it may be casting).
        if let media = viewModel.inlineMedia {
            let isShown = viewModel.isPlayerVisible && !viewModel.isModalPlayer
            let computedHeight: CGFloat? = containerWidth > 0
                ? (containerWidth / playerAspectRatio).rounded()
                : nil

            let optionJwt = BBNativePlayerJwt.playerOptionJwt(media.jsonUrl, playerJwt)

            // Keep BBPlayerState observation out of this body: BBPlayerState is @Observable,
            // so reading e.g. phase/volume/currentTime here would re-render the whole
            // BBChannelWithPlayerView on every player tick. The wrapper only observes isReady
            // (and PlayerFailureObserver, in its own modifier, the failure edges).
            // (castMode "auto" is set by the kit's SwiftUI wrapper on every player it creates.)
            StablePlayerWrapper(
                jsonUrl: BBNativePlayerJwt.withJwtQuery(media.jsonUrl, playerJwt),
                options: BBPlayerOptions(
                    autoPlay: media.autoplay ?? true,
                    continueWatching: shouldEnableContinueWatching(media),
                    custom: optionJwt.map { ["jwt": $0] }
                ),
                state: viewModel.nativePlayerState,
                context: buildContext(media),
                // No playlist-context reload with a JWT: loadClip(id:) makes the SDK fetch
                // the clip without the token, so JWT playback has no auto-advance until the
                // SDK sends the token itself (ADO 20857).
                clipId: optionJwt == nil ? contextReloadClipId(media) : nil
            )
            .modifier(PlayerFailureObserver(state: viewModel.nativePlayerState) { playerFailed = $0 })
            .id(playerGeneration)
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
            // Pause the inline player (kept alive, hidden) before the modal — prevents double
            // playback, also when it is still casting after Back (matches RN).
            viewModel.nativePlayerState.pause()
            viewModel.currentMedia = media
            viewModel.isModalPlayer = true
            viewModel.isPlayerVisible = true
            presentModalPlayer(media: media)
            return
        }

        let wasVisible = viewModel.isPlayerVisible && !viewModel.isModalPlayer
        let prevUrl = viewModel.inlineMedia?.jsonUrl
        let isCasting = viewModel.nativePlayerState.isCasting

        viewModel.currentMedia = media
        viewModel.inlineMedia = media
        viewModel.isModalPlayer = false
        viewModel.isPlayerVisible = true
        viewModel.playerState = .loading

        // shouldLoadOnPlay knows whether the player still has this clip loaded (it may have
        // auto-advanced, or hidePlayer unloaded it); decidePlayerLoad adds the JWT rule on
        // top. A needed load counts as a clip switch (prevUrl nil): with a token it becomes
        // a rebuild. Otherwise the clip is still loaded — shown, or hidden while casting
        // (hidePlayer skips the unload then: keptLoaded).
        let needsLoad = shouldLoadOnPlay(
            prevUrl: prevUrl,
            newUrl: media.jsonUrl,
            wasVisible: wasVisible,
            isCasting: isCasting,
            loadedClipId: viewModel.nativePlayerState.clipData?.id
        )
        switch BBNativePlayerJwt.decidePlayerLoad(
            prevUrl: needsLoad ? nil : prevUrl,
            newUrl: media.jsonUrl,
            wasVisible: wasVisible,
            keptLoaded: !needsLoad,
            jwt: jwt,
            playerJwt: playerJwt,
            playerFailed: wasVisible && playerFailed,
            isCasting: isCasting
        ) {
        case .rebuild:
            // Rebuilt on the jwt-carrying jsonUrl (see decidePlayerLoad). No playlist
            // context: the rebuilt player can't get buildContext(media) without a
            // content-ID load, which drops the token — so no auto-advance with a JWT
            // until the SDK sends the token itself (ADO 20857).
            rebuildPlayer(jwt)
        case .loadInPlace:
            // Reuse existing player: load new content without destroying.
            // Use entityId + entityType when available (matches RN loadWithContentIdAndType).
            // A freshly created player has no playerView yet, so these loads are no-ops there;
            // it starts from jsonUrl (plus StablePlayerWrapper's context load).
            let ctx = buildContext(media)
            let autoPlay = media.autoplay ?? true
            switch inlineLoad(for: media) {
            case .clipList(let id):
                viewModel.nativePlayerState.loadClipList(id: id, autoPlay: autoPlay)
            case .project(let id):
                viewModel.nativePlayerState.loadProject(id: id, autoPlay: autoPlay)
            case .clip(let id):
                viewModel.nativePlayerState.loadClip(id: id, autoPlay: autoPlay, context: ctx)
            case .none:
                break
            }
        case .resume:
            // Only a shown player resumes; a hidden one still casting keeps playing on its own.
            if wasVisible, media.autoplay != false {
                viewModel.nativePlayerState.play()
            }
        case .noAction:
            break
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

        var opts: [String: Any] = [
            "autoPlay": media.autoplay ?? true,
            "showBackArrow": true,
            "continueWatching": shouldEnableContinueWatching(media),
        ]
        if let jwt = BBNativePlayerJwt.playerOptionJwt(media.jsonUrl, jwt) { opts["jwt"] = jwt }
        let modalPlayer = BBNativePlayerKit.BBNativePlayer.createModalPlayerView(
            uiViewContoller: vc,
            jsonUrl: BBNativePlayerJwt.withJwtQuery(media.jsonUrl, jwt),
            options: opts
        )
        // castMode is not a setup option (the kit ignores it in `options`); set it like the
        // kit's SwiftUI wrapper does for inline players, so the modal auto-casts too.
        modalPlayer.setCastMode("auto")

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

    /// Clip to re-load with playlist context once a freshly created player is ready.
    /// nil for cliplists/projects (loadClip would treat their id as a clip id).
    private func contextReloadClipId(_ media: BBMediaInfo) -> String? {
        if case .clip(let id) = inlineLoad(for: media) { return id }
        return nil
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

/// Hosts the inline BBNativePlayer and is the only place that observes its BBPlayerState
/// (`isReady`), so continuous player-state changes don't re-render BBChannelWithPlayerView.
private struct StablePlayerWrapper: View {
    let options: BBPlayerOptions
    let state: BBNativePlayerKit_SwiftUI.BBPlayerState
    let context: [String: Any]?
    let clipId: String?

    /// jsonUrl the player is created with, fixed for this view's lifetime: the kit reads it
    /// once and asserts (DEBUG) when it changes; later content switches go through loadClip.
    @State private var creationJsonUrl: String

    init(jsonUrl: String, options: BBPlayerOptions, state: BBNativePlayerKit_SwiftUI.BBPlayerState,
         context: [String: Any]?, clipId: String?) {
        _creationJsonUrl = State(initialValue: jsonUrl)
        self.options = options
        self.state = state
        self.context = context
        self.clipId = clipId
    }

    /// A playlist-context load follows once the player is ready (see below).
    private var reloadsWithContext: Bool { context != nil && clipId != nil }

    var body: some View {
        BBNativePlayer(
            jsonUrl: creationJsonUrl,
            options: creationOptions,
            state: state
        )
        .onChange(of: state.isReady) { _, isReady in
            // Re-load with playlist context for auto-advance: the kit can only create a player
            // from jsonUrl, without context. The jsonUrl load then did not autoplay (see
            // creationOptions), so this is the one that starts playback — no restart.
            guard isReady, reloadsWithContext, let ctx = context, let clipId else { return }
            state.loadClip(id: clipId, autoPlay: options.autoPlay ?? true, context: ctx)
        }
    }

    private var creationOptions: BBPlayerOptions {
        guard reloadsWithContext else { return options }
        var opts = options
        opts.autoPlay = false
        return opts
    }
}

/// Back arrow: a quadratic-curve approximation of the web channel's backArrow.svg
/// (viewBox 0 0 31 20), as used by the RN SDK.
private struct BackArrowShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 31.0
        let sy = rect.height / 20.0
        var p = Path()
        // Shaft, bottom edge
        p.move(to: CGPoint(x: 6.617 * sx, y: 11.403 * sy))
        p.addLine(to: CGPoint(x: 29.062 * sx, y: 11.403 * sy))
        // Shaft, rounded right end
        p.addQuadCurve(to: CGPoint(x: 29.062 * sx, y: 7.603 * sy),
                        control: CGPoint(x: 31 * sx, y: 9.503 * sy))
        p.addLine(to: CGPoint(x: 6.617 * sx, y: 7.603 * sy))
        // Upper arm
        p.addLine(to: CGPoint(x: 11.061 * sx, y: 3.246 * sy))
        p.addQuadCurve(to: CGPoint(x: 8.318 * sx, y: 0.557 * sy),
                        control: CGPoint(x: 11.818 * sx, y: 1.299 * sy))
        p.addQuadCurve(to: CGPoint(x: 0.568 * sx, y: 8.155 * sy),
                        control: CGPoint(x: 7.561 * sx, y: -0.186 * sy))
        // Left tip
        p.addQuadCurve(to: CGPoint(x: 0.568 * sx, y: 10.845 * sy),
                        control: CGPoint(x: -0.189 * sx, y: 9.5 * sy))
        // Lower arm
        p.addLine(to: CGPoint(x: 8.318 * sx, y: 18.443 * sy))
        p.addQuadCurve(to: CGPoint(x: 11.061 * sx, y: 15.754 * sy),
                        control: CGPoint(x: 10.304 * sx, y: 19.186 * sy))
        p.addLine(to: CGPoint(x: 6.617 * sx, y: 11.403 * sy))
        p.closeSubpath()
        return p
    }
}

// MARK: - Player failure observer

/// Tracks whether the inline player failed: an error arrives (`state.error` becomes
/// non-nil) or the player state turns `.error` → failed; the state turns `.playing`,
/// or `isPlaying` turns true, for the main content (not an ad) → not failed
/// (`BBNativePlayerJwt.failedChange(for:adPlaying:)`); other states leave it.
/// The state carries both edges: it also catches a repeat of the same error text,
/// which the sticky `state.error` doesn't, and a recovery while `isPlaying` stayed true.
/// In its own modifier so only this small view re-renders on those state changes.
/// Known limit (player kit, inherited): for content-protection rule errors the iOS kit
/// calls `didFailWithError(nil)` — the shared module sends the reason under `msg`, the
/// kit reads `error` — so those don't count as failed unless the state also turns
/// `.error`. Tracked in ADO 20857 (bbnativeplayerkit-swift#536, the kit will read
/// `msg`); remove this note once a kit release with that fix is the minimum. An
/// expired token that ends on embed_failed does count (non-nil reason).
struct PlayerFailureObserver: ViewModifier {
    let state: BBPlayerState
    let onChange: (Bool) -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: state.error) { _, error in if error != nil { onChange(true) } }
            .onChange(of: state.playerState) { _, playerState in
                if let change = BBNativePlayerJwt.failedChange(for: playerState, adPlaying: state.isAdPlaying) {
                    onChange(change)
                }
            }
            // An ad ended while the state says PLAYING: the content plays on → recovered.
            .onChange(of: state.isAdPlaying) { _, adPlaying in
                if let change = BBNativePlayerJwt.failedChange(for: state.playerState, adPlaying: adPlaying) {
                    onChange(change)
                }
            }
            .onChange(of: state.isPlaying) { _, playing in
                if let change = BBNativePlayerJwt.failedChange(error: false, playing: playing, adPlaying: state.isAdPlaying) {
                    onChange(change)
                }
            }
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
