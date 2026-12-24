import SwiftUI
import WebKit
import os.log

private let log = Logger(subsystem: "com.bluebillywig.bbchannel", category: "BBChannel")

/// Container for all BBChannelView event callbacks.
/// Pass a single `callbacks:` parameter instead of 20+ individual closures.
public struct BBChannelCallbacks {
    public var onReady: (() -> Void)?
    public var onError: ((BBErrorEvent) -> Void)?
    public var onNavigate: ((BBNavigationEvent) -> Void)?
    public var onNavigationStateChange: ((BBNavigationState) -> Void)?
    public var onCanGoBackChange: ((Bool) -> Void)?
    public var onSearch: ((BBSearchEvent) -> Void)?
    public var onMediaPlay: ((BBMediaInfo) -> Void)?
    public var onMediaPause: ((BBMediaInfo) -> Void)?
    public var onMediaEnd: ((BBMediaInfo) -> Void)?
    public var onFirstPlayerMedia: ((BBMediaInfo) -> Void)?
    public var onPlayerEvent: ((BBPlayerEvent) -> Void)?
    public var onPlayerStateChange: ((BBPlayerStateEvent) -> Void)?
    public var onTimeUpdate: ((BBTimeUpdateEvent) -> Void)?
    public var onClipLoaded: ((BBClipLoadedEvent) -> Void)?
    public var onAdStart: ((BBAdEvent) -> Void)?
    public var onAdEnd: ((BBAdEvent) -> Void)?
    public var onPlayersChange: (([BBRegisteredPlayer]) -> Void)?
    public var onActivePlayerChange: ((String?) -> Void)?
    public var onAnalyticsEvent: ((BBAnalyticsEvent) -> Void)?
    public var onExternalLink: ((String) -> Void)?

    public init(
        onReady: (() -> Void)? = nil,
        onError: ((BBErrorEvent) -> Void)? = nil,
        onNavigate: ((BBNavigationEvent) -> Void)? = nil,
        onNavigationStateChange: ((BBNavigationState) -> Void)? = nil,
        onCanGoBackChange: ((Bool) -> Void)? = nil,
        onSearch: ((BBSearchEvent) -> Void)? = nil,
        onMediaPlay: ((BBMediaInfo) -> Void)? = nil,
        onMediaPause: ((BBMediaInfo) -> Void)? = nil,
        onMediaEnd: ((BBMediaInfo) -> Void)? = nil,
        onFirstPlayerMedia: ((BBMediaInfo) -> Void)? = nil,
        onPlayerEvent: ((BBPlayerEvent) -> Void)? = nil,
        onPlayerStateChange: ((BBPlayerStateEvent) -> Void)? = nil,
        onTimeUpdate: ((BBTimeUpdateEvent) -> Void)? = nil,
        onClipLoaded: ((BBClipLoadedEvent) -> Void)? = nil,
        onAdStart: ((BBAdEvent) -> Void)? = nil,
        onAdEnd: ((BBAdEvent) -> Void)? = nil,
        onPlayersChange: (([BBRegisteredPlayer]) -> Void)? = nil,
        onActivePlayerChange: ((String?) -> Void)? = nil,
        onAnalyticsEvent: ((BBAnalyticsEvent) -> Void)? = nil,
        onExternalLink: ((String) -> Void)? = nil
    ) {
        self.onReady = onReady
        self.onError = onError
        self.onNavigate = onNavigate
        self.onNavigationStateChange = onNavigationStateChange
        self.onCanGoBackChange = onCanGoBackChange
        self.onSearch = onSearch
        self.onMediaPlay = onMediaPlay
        self.onMediaPause = onMediaPause
        self.onMediaEnd = onMediaEnd
        self.onFirstPlayerMedia = onFirstPlayerMedia
        self.onPlayerEvent = onPlayerEvent
        self.onPlayerStateChange = onPlayerStateChange
        self.onTimeUpdate = onTimeUpdate
        self.onClipLoaded = onClipLoaded
        self.onAdStart = onAdStart
        self.onAdEnd = onAdEnd
        self.onPlayersChange = onPlayersChange
        self.onActivePlayerChange = onActivePlayerChange
        self.onAnalyticsEvent = onAnalyticsEvent
        self.onExternalLink = onExternalLink
    }
}

/// A SwiftUI view that wraps a WKWebView to display a Blue Billywig channel.
///
/// Usage:
/// ```swift
/// BBChannelView(
///     channelUrl: "https://demo.bbvms.com/ch/123.json",
///     options: BBChannelOptions(autoPlay: true),
///     callbacks: BBChannelCallbacks(
///         onReady: { print("Channel ready") },
///         onMediaPlay: { media in print("Playing: \(media.title ?? "")") }
///     )
/// )
/// ```
public struct BBChannelView: UIViewRepresentable {
    public let channelUrl: String
    public var options: BBChannelOptions
    public var initialNavigationState: BBNavigationState?

    // MARK: - Callbacks

    public var callbacks: BBChannelCallbacks

    // MARK: - ViewModel binding (optional)

    /// When provided, the coordinator registers itself with this view model
    /// so the view model can send JS commands to the WebView.
    public var viewModel: BBChannelViewModel?

    // MARK: - Init

    public init(
        channelUrl: String,
        options: BBChannelOptions = BBChannelOptions(),
        initialNavigationState: BBNavigationState? = nil,
        viewModel: BBChannelViewModel? = nil,
        callbacks: BBChannelCallbacks = BBChannelCallbacks()
    ) {
        self.channelUrl = channelUrl
        self.options = options
        self.initialNavigationState = initialNavigationState
        self.viewModel = viewModel
        self.callbacks = callbacks
    }

    // MARK: - UIViewRepresentable

    /// Shared process pool across all BBChannelView instances to reduce memory and CPU.
    /// Without this, each WKWebView spawns a separate WebContent process.
    private static let sharedProcessPool = WKProcessPool()

    public func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.processPool = Self.sharedProcessPool

        let contentController = config.userContentController
        contentController.add(WeakScriptMessageHandler(context.coordinator), name: "bbChannel")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.scrollView.isScrollEnabled = true
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = true
        webView.backgroundColor = UIColor(white: 0.118, alpha: 1)
        webView.allowsLinkPreview = false
        webView.allowsBackForwardNavigationGestures = false

        #if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
        #endif

        context.coordinator.webView = webView
        context.coordinator.loadChannelHTML()

        // Register with view model
        if let viewModel = viewModel {
            Task { @MainActor in
                viewModel.coordinator = context.coordinator
            }
        }

        return webView
    }

    public static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.parent.viewModel?.cleanupPendingRequests()
        coordinator.webView = nil
        coordinator.parent.viewModel?.coordinator = nil
        coordinator.parent.viewModel?.isReady = false
        webView.stopLoading()
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.navigationDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
    }

    public func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    // MARK: - Weak Script Message Handler

    private class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
        weak var delegate: WKScriptMessageHandler?

        init(_ delegate: WKScriptMessageHandler) {
            self.delegate = delegate
        }

        func userContentController(
            _ controller: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            delegate?.userContentController(controller, didReceive: message)
        }
    }

    // MARK: - Coordinator

    public class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: BBChannelView
        weak var webView: WKWebView?
        private var isReady = false
        private var commandQueue: [String] = []
        var queuedCommands: [String] { commandQueue }

        /// Automatic WebView recoveries allowed within 30 s of becoming ready
        static let maxProcessRecoveries = 3
        /// A page that stayed ready this long counts as healthy; its death starts a fresh incident
        static let stableUptime: TimeInterval = 30
        /// Automatic recoveries in the current incident; stops a crash loop
        private(set) var processRecoveries = 0
        /// When the page last reported READY; cleared when the process dies
        private var readyAt: Date?
        /// Injectable clock for tests
        var now: () -> Date = Date.init

        init(_ parent: BBChannelView) {
            self.parent = parent
        }

        // MARK: WKScriptMessageHandler

        // Throttle: skip TIME_UPDATE/ANALYTICS/PLAYER_EVENT unless enough time passed
        private var lastTimeUpdate: CFTimeInterval = 0
        private var lastAnalytics: CFTimeInterval = 0
        private static let timeUpdateInterval: CFTimeInterval = 0.25 // 4/sec max (RN batches these)

        public func userContentController(
            _ controller: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "bbChannel",
                  let body = message.body as? String else {
                return
            }

            // Fast-path: extract type without full JSON parse for throttled messages
            // JSON format: {"type":"TYPE",...} — find type value via string scan
            let fastType = extractType(from: body)

            // Throttle high-frequency messages: skip full JSON parse if no callback
            if let ft = fastType {
                let now = CACurrentMediaTime()
                switch ft {
                case "TIME_UPDATE":
                    guard parent.callbacks.onTimeUpdate != nil else { return }
                    guard now - lastTimeUpdate >= Self.timeUpdateInterval else { return }
                    lastTimeUpdate = now
                case "PLAYER_EVENT":
                    guard parent.callbacks.onPlayerEvent != nil else { return }
                case "ANALYTICS":
                    guard parent.callbacks.onAnalyticsEvent != nil else { return }
                    guard now - lastAnalytics >= 1.0 else { return }
                    lastAnalytics = now
                default:
                    break
                }
            }

            // Full JSON parse only for messages that passed throttle
            guard let data = body.data(using: .utf8) else { return }

            let json: [String: Any]
            let type: String
            do {
                guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let t = parsed["type"] as? String else { return }
                json = parsed
                type = t
            } catch {
                log.warning("Failed to parse message JSON: \(error.localizedDescription)")
                return
            }

            let payload = json["payload"] as? [String: Any] ?? [:]
            let requestId = json["requestId"] as? String ?? payload["requestId"] as? String
            handleMessage(type: type, payload: payload, requestId: requestId)
        }

        /// Extract "type" value from JSON string without full parse (O(n) scan, no allocation)
        private func extractType(from body: String) -> String? {
            guard let typeRange = body.range(of: "\"type\":\"") else { return nil }
            let start = typeRange.upperBound
            guard let endRange = body[start...].range(of: "\"") else { return nil }
            return String(body[start..<endRange.lowerBound])
        }

        // MARK: Message Handling

        /// Invoke a callback on the current callbacks struct.
        /// Centralizes dispatch so future instrumentation (logging, metrics) can be added once.
        private func invokeCallback(_ block: (BBChannelCallbacks) -> Void) {
            block(parent.callbacks)
        }

        func handleMessage(type: String, payload: [String: Any], requestId: String? = nil) {
            switch type {
            case "READY":
                isReady = true
                readyAt = now()
                flushCommandQueue()
                invokeCallback { $0.onReady?() }
                parent.viewModel?.isReady = true

            case "ERROR", "RENDER_ERROR", "LOAD_ERROR":
                if let event = decode(BBErrorEvent.self, from: payload, context: type) {
                    invokeCallback { $0.onError?(event) }
                }

            case "NAVIGATION":
                let navEvent = buildNavigationEvent(from: payload)
                invokeCallback { $0.onNavigate?(navEvent) }

            case "NAVIGATION_STATE_CHANGE":
                if let stateDict = payload["state"] as? [String: Any],
                   let state = decode(BBNavigationState.self, from: stateDict, context: "NAVIGATION_STATE_CHANGE.state") {
                    invokeCallback { $0.onNavigationStateChange?(state) }
                }
                if let canGoBack = payload["canGoBack"] as? Bool {
                    invokeCallback { $0.onCanGoBackChange?(canGoBack) }
                    if parent.viewModel?.canGoBack != canGoBack {
                        parent.viewModel?.canGoBack = canGoBack
                    }
                }

            case "CAN_GO_BACK_CHANGE":
                if let canGoBack = payload["canGoBack"] as? Bool {
                    invokeCallback { $0.onCanGoBackChange?(canGoBack) }
                    if parent.viewModel?.canGoBack != canGoBack {
                        parent.viewModel?.canGoBack = canGoBack
                    }
                }

            case "SEARCH":
                if let event = decode(BBSearchEvent.self, from: payload, context: type) {
                    invokeCallback { $0.onSearch?(event) }
                }

            case "MEDIA_PLAY", "INLINE_PLAYER_PLAY":
                if var info = decode(BBMediaInfo.self, from: payload, context: type) {
                    if type == "INLINE_PLAYER_PLAY" {
                        info.isInlinePlayer = true
                    }
                    invokeCallback { $0.onMediaPlay?(info) }
                }

            case "MEDIA_PAUSE":
                if let info = decode(BBMediaInfo.self, from: payload, context: type) {
                    invokeCallback { $0.onMediaPause?(info) }
                }

            case "MEDIA_END":
                if let info = decode(BBMediaInfo.self, from: payload, context: type) {
                    invokeCallback { $0.onMediaEnd?(info) }
                }

            case "PLAYER_STATE":
                if let event = decode(BBPlayerStateEvent.self, from: payload, context: type) {
                    invokeCallback { $0.onPlayerStateChange?(event) }
                }

            case "FIRST_PLAYER_MEDIA":
                if let info = decode(BBMediaInfo.self, from: payload, context: type) {
                    invokeCallback { $0.onFirstPlayerMedia?(info) }
                }

            case "PLAYER_EVENT":
                let eventType = payload["type"] as? String ?? "unknown"
                let eventData = payload["data"] as? [String: Any] ?? payload
                invokeCallback { $0.onPlayerEvent?(BBPlayerEvent(type: eventType, data: eventData)) }

            case "TIME_UPDATE":
                if let event = decode(BBTimeUpdateEvent.self, from: payload, context: type) {
                    invokeCallback { $0.onTimeUpdate?(event) }
                }

            case "CLIP_LOADED":
                invokeCallback { $0.onClipLoaded?(BBClipLoadedEvent(raw: payload)) }

            case "AD_START":
                invokeCallback { $0.onAdStart?(BBAdEvent(raw: payload)) }

            case "AD_END":
                invokeCallback { $0.onAdEnd?(BBAdEvent(raw: payload)) }

            case "PLAYERS_CHANGE":
                if let players = payload["players"] as? [[String: Any]] {
                    let decoded = players.compactMap { decode(BBRegisteredPlayer.self, from: $0, context: "PLAYERS_CHANGE.player") }
                    invokeCallback { $0.onPlayersChange?(decoded) }
                }

            case "ACTIVE_PLAYER_CHANGE":
                let playerId = payload["playerId"] as? String
                invokeCallback { $0.onActivePlayerChange?(playerId) }

            case "ANALYTICS":
                let sessionId = payload["sessionId"] as? String
                let eventCode = payload["eventCode"] as? String ?? ""
                let properties = payload["properties"] as? [String: Any] ?? [:]
                invokeCallback { $0.onAnalyticsEvent?(BBAnalyticsEvent(
                    eventCode: eventCode,
                    sessionId: sessionId,
                    properties: properties
                )) }

            case "EXTERNAL_LINK":
                if let url = payload["url"] as? String {
                    if parent.callbacks.onExternalLink != nil {
                        invokeCallback { $0.onExternalLink?(url) }
                    } else if let linkUrl = URL(string: url) {
                        UIApplication.shared.open(linkUrl)
                    }
                }

            // Async response messages
            case "NAVIGATION_STATE_RESPONSE":
                if let reqId = requestId {
                    if let stateDict = payload["state"] as? [String: Any],
                       let state = decode(BBNavigationState.self, from: stateDict, context: "NAVIGATION_STATE_RESPONSE") {
                        parent.viewModel?.resolveRequest(requestId: reqId, value: state)
                    } else {
                        // getNavigationState returns non-optional BBNavigationState,
                        // so a missing/invalid state must surface as a typed error
                        // rather than a `nil`-resume the caller can't represent.
                        log.warning("NAVIGATION_STATE_RESPONSE missing or invalid 'state' payload")
                        parent.viewModel?.failRequest(requestId: reqId, error: BBChannelError.malformedResponse)
                    }
                }

            case "PLAYER_STATE_RESPONSE":
                if let reqId = requestId {
                    // getPlayerState returns BBPlayerStateSnapshot? (optional),
                    // so passing nil is valid and resolves to .some(.none) via
                    // `as? T` in the resolver.
                    let state = decode(BBPlayerStateSnapshot.self, from: payload, context: "PLAYER_STATE_RESPONSE")
                    parent.viewModel?.resolveRequest(requestId: reqId, value: state)
                }

            case "PLAYERS_RESPONSE":
                if let reqId = requestId {
                    if let players = payload["players"] as? [[String: Any]] {
                        let decoded = players.compactMap { decode(BBRegisteredPlayer.self, from: $0, context: "PLAYERS_RESPONSE") }
                        parent.viewModel?.resolveRequest(requestId: reqId, value: decoded)
                    } else {
                        log.warning("PLAYERS_RESPONSE missing 'players' payload")
                        parent.viewModel?.resolveRequest(requestId: reqId, value: [BBRegisteredPlayer]())
                    }
                }

            default:
                log.debug("Unhandled message type: \(type)")
            }
        }

        private func buildNavigationEvent(from payload: [String: Any]) -> BBNavigationEvent {
            let pageType = payload["pageType"] as? String ?? "main"
            let canGoBack = payload["canGoBack"] as? Bool ?? false
            let stackDepth = payload["stackDepth"] as? Int ?? 0
            let entity: BBMediaInfo? = (payload["entity"] as? [String: Any]).flatMap {
                decode(BBMediaInfo.self, from: $0, context: "NAVIGATION.entity")
            }
            let state: BBNavigationState? = (payload["state"] as? [String: Any]).flatMap {
                decode(BBNavigationState.self, from: $0, context: "NAVIGATION.state")
            }
            return BBNavigationEvent(
                pageType: pageType,
                canGoBack: canGoBack,
                stackDepth: stackDepth,
                contentId: state?.contentId,
                contentType: state?.contentType,
                entity: entity,
                state: state
            )
        }

        // MARK: Decode Helper

        private func decode<T: Decodable>(_ type: T.Type, from value: Any?, context: String = "") -> T? {
            guard let value = value else { return nil }
            guard JSONSerialization.isValidJSONObject(value) else {
                log.warning("Invalid JSON object for \(context): \(String(describing: type))")
                return nil
            }
            do {
                let data = try JSONSerialization.data(withJSONObject: value)
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                log.warning("Failed to decode \(String(describing: type)) for \(context): \(error.localizedDescription)")
                return nil
            }
        }

        // MARK: JS Evaluation

        /// Evaluate JavaScript in the WebView. Queues commands until READY.
        func evaluateJS(_ js: String) {
            if isReady {
                guard let wv = webView else {
                    log.warning("Command dropped (webView is nil): \(js.prefix(80))")
                    return
                }
                wv.evaluateJavaScript(js, completionHandler: nil)
            } else {
                if commandQueue.count < 50 {
                    commandQueue.append(js)
                } else {
                    log.warning("Command queue full (50), dropping: \(js.prefix(80))")
                }
            }
        }

        private func flushCommandQueue() {
            guard let wv = webView else {
                log.warning("Cannot flush \(self.commandQueue.count) pending commands: webView is nil")
                return
            }
            for js in commandQueue {
                wv.evaluateJavaScript(js, completionHandler: nil)
            }
            commandQueue.removeAll()
        }

        /// Generate the channel HTML from the current options and load it.
        /// Used for the first load and for recovery after the WebView process died.
        func loadChannelHTML() {
            let html = BBChannelHTMLGenerator.generateHTML(
                channelUrl: parent.channelUrl,
                options: parent.options,
                initialNavigationState: parent.initialNavigationState
            )

            // Use CDN domain as baseURL so relative script loads work
            let baseURL = URL(string: parent.options.bundleUrl ?? "https://cdn.bluebillywig.com")
            webView?.loadHTMLString(html, baseURL: baseURL)
        }

        // MARK: WKNavigationDelegate - Process Recovery

        /// iOS kills the WKWebView content process under memory pressure or while the
        /// view is off-screen. The view stays mounted but blank and no page script runs,
        /// so reload from fresh HTML and replay the imperatively set tokens.
        public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            handleProcessTerminated(reason: "content-process-terminated")
        }

        func handleProcessTerminated(reason: String) {
            parent.viewModel?.cleanupPendingRequests()
            isReady = false
            parent.viewModel?.isReady = false
            parent.viewModel?.canGoBack = false

            if let readyAt, now().timeIntervalSince(readyAt) >= Self.stableUptime {
                processRecoveries = 0
            }
            readyAt = nil

            let recoverable = processRecoveries < Self.maxProcessRecoveries
            let message = recoverable
                ? "WebView process terminated (\(reason)); reloading"
                : "WebView process terminated repeatedly (\(reason)); giving up"
            log.error("\(message)")
            invokeCallback { $0.onError?(BBErrorEvent(
                code: "WEBVIEW_PROCESS_TERMINATED",
                message: message,
                details: BBErrorDetails(reason: reason, recovering: recoverable)
            )) }
            guard recoverable else { return }
            processRecoveries += 1

            queueTokenReplay()
            loadChannelHTML()
        }

        /// Reload from fresh HTML with a full crash-loop budget. Unlike `WKWebView.reload()`
        /// this also works on a view whose content process is gone, and replays the tokens.
        func reloadFromFreshHTML() {
            parent.viewModel?.cleanupPendingRequests()
            isReady = false
            parent.viewModel?.isReady = false
            parent.viewModel?.canGoBack = false
            processRecoveries = 0
            readyAt = nil
            queueTokenReplay()
            loadChannelHTML()
        }

        /// Queued commands run when the new page reports READY. Drop stale ones;
        /// tokens set through the view model are rebuilt from `options` only.
        private func queueTokenReplay() {
            commandQueue.removeAll()
            guard let vm = parent.viewModel else { return }
            if let jwt = vm.runtimeJwt {
                let val = jwt.map { "'\(vm.safeJSString($0))'" } ?? "null"
                commandQueue.append("window.__bbChannelSetJwt(\(val))")
            }
            if let token = vm.runtimeRpcToken {
                let val = token.map { "'\(vm.safeJSString($0))'" } ?? "null"
                commandQueue.append("window.__bbChannelSetRpcToken(\(val))")
            }
        }

        // MARK: WKNavigationDelegate - URL Filtering

        public func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            let scheme = url.scheme ?? ""

            // Allow about: URLs only (data: blocked to prevent XSS via bridge)
            if scheme == "about" {
                decisionHandler(.allow)
                return
            }

            // Block data: URLs (potential XSS vector)
            if scheme == "data" {
                log.warning("Blocked data: URL navigation")
                decisionHandler(.cancel)
                return
            }

            let host = url.host ?? ""

            // Allow Blue Billywig domains and localhost
            if host.hasSuffix("bluebillywig.com")
                || host.hasSuffix("bbvms.com")
                || host == "localhost"
                || host == "127.0.0.1" {
                decisionHandler(.allow)
                return
            }

            // External link — notify callback or open in system browser (matches RN Linking.openURL)
            if parent.callbacks.onExternalLink != nil {
                invokeCallback { $0.onExternalLink?(url.absoluteString) }
            } else {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }

        // MARK: WKNavigationDelegate - Error Handling

        public func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            let msg = "WebView provisional navigation failed: \(error.localizedDescription)"
            log.error("\(msg)")
            invokeCallback { $0.onError?(BBErrorEvent(code: "WEBVIEW_ERROR", message: msg)) }
        }

        public func webView(
            _ webView: WKWebView,
            didFail navigation: WKNavigation!,
            withError error: Error
        ) {
            let msg = "WebView navigation failed: \(error.localizedDescription)"
            log.error("\(msg)")
            invokeCallback { $0.onError?(BBErrorEvent(code: "WEBVIEW_ERROR", message: msg)) }
        }
    }
}

