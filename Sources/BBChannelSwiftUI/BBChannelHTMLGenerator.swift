import Foundation

/// Generates the HTML content loaded into the WKWebView.
/// Direct port of generateChannelHTML() from the React Native SDK.
public struct BBChannelHTMLGenerator {

    /// Default CDN URL for the channel-native loader script.
    public static let defaultBundleURL = "https://cdn.bluebillywig.com/apps/channel/latest/channel-native.js"

    // MARK: - Public

    /// Generate the full HTML document for the channel WebView.
    ///
    /// - Parameters:
    ///   - channelUrl: URL to the channel JSON configuration (e.g. `https://demo.bbvms.com/ch/123.json`)
    ///   - options: Channel configuration options
    ///   - initialNavigationState: Optional navigation state for deep linking / state restoration
    /// - Returns: A complete HTML string ready to be loaded via `loadHTMLString`.
    public static func generateHTML(
        channelUrl: String,
        options: BBChannelOptions = BBChannelOptions(),
        initialNavigationState: BBNavigationState? = nil
    ) -> String {
        // Use bundled JS when both bridge + channel are provided (takes priority over CDN)
        let useBundledJS = options.bundledNativeBridgeJS != nil && options.bundledChannelJS != nil

        // Resolve and validate bundle URL (only used when not bundled)
        var resolvedBundleUrl = defaultBundleURL
        if let bundleUrl = options.bundleUrl {
            if isValidBundleUrl(bundleUrl) {
                resolvedBundleUrl = bundleUrl
            } else {
                print("[BBChannel] Invalid bundleUrl \"\(bundleUrl)\" — must be https://*.bluebillywig.com. Using default.")
            }
        }

        // Build query parameters
        var queryItems: [String] = []
        if !options.searchBar {
            queryItems.append("searchBar=false")
        }
        if options.noStats {
            queryItems.append("noStats=true")
        }

        let fullUrl: String
        if queryItems.isEmpty {
            fullUrl = channelUrl
        } else {
            let separator = channelUrl.contains("?") ? "&" : "?"
            fullUrl = channelUrl + separator + queryItems.joined(separator: "&")
        }

        // Serialize initial navigation state
        let initialNavStateJS: String
        if let state = initialNavigationState,
           let data = try? JSONEncoder().encode(state),
           let json = String(data: data, encoding: .utf8) {
            initialNavStateJS = json
        } else {
            initialNavStateJS = "null"
        }

        let nativePlayerMode = options.nativePlayerMode
        let bgColor = nativePlayerMode ? "#1e1e1e" : "#000"

        let nativePlayerCSS: String
        if nativePlayerMode {
            nativePlayerCSS = """
            /* Native mode: hide main page content when detail page is active.
               This eliminates all bleed-through without fighting individual CSS rules. */
            .bb-channel-app.detail-page-active > *:not(.overlay-wrapper),
            .bb-channel-app.overview-page-active > *:not(.overlay-wrapper),
            .bb-channel-app.search-page-active > *:not(.overlay-wrapper) {
              display: none !important;
            }
            /* Native mode: remove dialog backdrop (prevents dark bar between player and content) */
            dialog.overlay-wrapper::backdrop {
              background: transparent !important;
              backdrop-filter: none !important;
            }
            """
        } else {
            nativePlayerCSS = ""
        }

        // Build script loading block: bundled inline JS or CDN fetch
        let scriptBlock: String
        if useBundledJS {
            let safeBridge = options.bundledNativeBridgeJS!.replacingOccurrences(of: "</", with: "<\\/")
            let safeChannel = options.bundledChannelJS!.replacingOccurrences(of: "</", with: "<\\/")
            scriptBlock = """
            <!-- Bundled channel JS (no CDN fetch needed) -->
            <script>\(safeBridge)</script>
            <script>\(safeChannel)</script>
            <script>window.__bbOnLoaded && window.__bbOnLoaded();</script>
            """
        } else {
            scriptBlock = """
            <!-- Load channel bundle from CDN -->
            <script>
              (function() {
                var ts = Date.now();
                var base = \(safeJSValue(resolvedBundleUrl)).replace(/channel-native\\.js$/, '').replace(/channel\\.js$/, '');
                function loadScript(url) {
                  return new Promise(function(resolve, reject) {
                    var s = document.createElement('script');
                    s.src = url + '?_=' + ts;
                    s.crossOrigin = 'anonymous';
                    s.onload = resolve;
                    s.onerror = function() { reject(new Error('Failed to load: ' + url)); };
                    document.head.appendChild(s);
                  });
                }
                loadScript(base + 'native-bridge.js')
                  .then(function() { return loadScript(base + 'channel.js'); })
                  .then(function() { window.__bbOnLoaded && window.__bbOnLoaded(); })
                  .catch(function(e) {
                    console.error('[loader]', e);
                    window.ReactNativeWebView && window.ReactNativeWebView.postMessage(JSON.stringify({
                      type: 'LOAD_ERROR', payload: { message: e.message }
                    }));
                  });
              })();
            </script>
            """
        }

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
          <title>BB Channel</title>
          <style>
            * { box-sizing: border-box; margin: 0; padding: 0; -webkit-tap-highlight-color: transparent !important; }
            html, body {
              width: 100%;
              height: 100vh;
              overflow: hidden;
              background: \(bgColor);
            }
            #bb-channel-root {
              width: 100%;
              height: 100vh;
              overflow: hidden;
            }
            /* Force channel components to use viewport height */
            .bb-channel-wrapper,
            .bb-channel-app {
              height: 100vh !important;
            }
            /* Hide scrollbars */
            ::-webkit-scrollbar { display: none; }
            \(nativePlayerCSS)
          </style>
        </head>
        <body>
          <div id="bb-channel-root"></div>

          <script>
            // Shim: route postMessage to WKWebView message handler
            window.ReactNativeWebView = {
              postMessage: function(msg) {
                window.webkit.messageHandlers.bbChannel.postMessage(msg);
              }
            };

            // Set explicit viewport height once on load (matches RN SDK — no resize listener)
            (function setViewportHeight() {
              var vh = window.innerHeight;
              if (vh > 0) {
                document.documentElement.style.height = vh + 'px';
                document.body.style.height = vh + 'px';
                var target = document.getElementById('bb-channel-root');
                if (target) target.style.height = vh + 'px';
              }
            })();

            // Bridge to native
            window.BBNativeBridge = {
              postMessage: function(type, payload) {
                if (window.ReactNativeWebView) {
                  window.ReactNativeWebView.postMessage(JSON.stringify({ type: type, payload: payload }));
                }
              }
            };

            // Helper to extract error message from various error types
            function extractErrorMessage(err) {
              if (!err) return 'Unknown error';
              if (typeof err === 'string') return err;
              if (err.detail !== undefined) {
                var detail = err.detail;
                if (typeof detail === 'string') return detail;
                if (detail && typeof detail === 'object') {
                  return detail.message || detail.error || detail.msg || JSON.stringify(detail);
                }
                return String(detail);
              }
              if (err.message) return err.message;
              if (err.error && err.error.message) return err.error.message;
              return String(err);
            }

            // Check if error message should be suppressed (benign/expected errors)
            function shouldSuppressError(msg) {
              if (!msg || typeof msg !== 'string') return false;
              var lowerMsg = msg.toLowerCase();
              if (lowerMsg.indexOf('resizeobserver') !== -1 && lowerMsg.indexOf('loop') !== -1) return true;
              if (msg === 'Script error.' || msg === 'Script error') return true;
              if (msg === 'Unknown error' || lowerMsg === 'unknown error') return true;
              if (msg.indexOf('[object ') !== -1) return true;
              if (lowerMsg.indexOf('customevent') !== -1) return true;
              if (lowerMsg.indexOf('[object event]') !== -1) return true;
              return false;
            }

            // Global error handler
            window.onerror = function(msg, url, line, col, err) {
              if (typeof msg !== 'string') return true;
              var errMsg = extractErrorMessage(msg);
              if (shouldSuppressError(errMsg)) return true;
              if (line) errMsg += ' at line ' + line;
              if (err && err.stack) errMsg += ': ' + err.stack.substring(0, 500);
              window.BBNativeBridge.postMessage('ERROR', { code: 'JS_ERROR', message: errMsg });
              return false;
            };

            // Handle unhandled promise rejections
            window.onunhandledrejection = function(event) {
              var errMsg = extractErrorMessage(event.reason);
              if (shouldSuppressError(errMsg)) return;
              window.BBNativeBridge.postMessage('ERROR', { code: 'UNHANDLED_REJECTION', message: errMsg });
            };

            // Handle CustomEvents dispatched to window
            window.addEventListener('error', function(event) {
              if (event instanceof ErrorEvent) return;
              var errMsg;
              if (event instanceof CustomEvent) {
                errMsg = extractErrorMessage(event.detail);
              } else {
                errMsg = extractErrorMessage(event);
              }
              if (shouldSuppressError(errMsg)) return;
              window.BBNativeBridge.postMessage('ERROR', { code: 'CUSTOM_ERROR', message: errMsg });
            }, true);

            // Configuration
            window.bbChannelConfig = {
              channelUrl: \(safeJSValue(fullUrl)),
              autoPlay: \(safeJSValue(options.autoPlay)),
              jwt: \(safeJSValue(options.jwt)),
              rpcToken: \(safeJSValue(options.rpcToken)),
              playout: \(safeJSValue(options.playout)),
              contentId: \(safeJSValue(options.contentId)),
              contentType: \(safeJSValue(options.contentType)),
              initialNavigationState: \(initialNavStateJS),
              nativePlayerMode: \(safeJSValue(nativePlayerMode))
            };

            // Initialize channel after all bundles are loaded
            window.__bbOnLoaded = function initChannel() {
              var config = window.bbChannelConfig;

              fetch(config.channelUrl)
                .then(function(response) {
                  if (!response.ok) throw new Error('HTTP ' + response.status);
                  return response.json();
                })
                .then(function(opts) {
                  opts.isNativeMode = true;

                  if (config.nativePlayerMode) {
                    opts.nativePlayerMode = true;
                  }

                  if (config.jwt) {
                    opts.requestParams = opts.requestParams || {};
                    opts.requestParams.jwt = config.jwt;
                  }
                  if (config.rpcToken) {
                    opts.requestParams = opts.requestParams || {};
                    opts.requestParams.rpctoken = config.rpcToken;
                  }

                  if (config.contentId) {
                    opts.embedData = opts.embedData || {};
                    opts.embedData.contentId = config.contentId;
                    opts.embedData.contentIndicator = config.contentType === 'mediacliplist' ? 'l' : 'c';
                  }

                  if (config.initialNavigationState) {
                    opts.initialNavigationState = config.initialNavigationState;
                  }

                  opts.target = document.getElementById('bb-channel-root');

                  if (window.bluebillywig && window.bluebillywig.Channel) {
                    try {
                      new window.bluebillywig.Channel(opts);
                      window.BBNativeBridge.postMessage('READY', {});
                    } catch (e) {
                      window.BBNativeBridge.postMessage('ERROR', {
                        code: 'CHANNEL_ERROR',
                        message: 'Channel initialization failed: ' + e.message
                      });
                    }
                  } else {
                    window.BBNativeBridge.postMessage('ERROR', {
                      code: 'INIT_ERROR',
                      message: 'Channel bundle not loaded properly'
                    });
                  }
                })
                .catch(function(error) {
                  window.BBNativeBridge.postMessage('ERROR', {
                    code: 'FETCH_ERROR',
                    message: 'Failed to load channel configuration: ' + error.message
                  });
                });
            }
          </script>

          \(scriptBlock)
        </body>
        </html>
        """
    }

    // MARK: - Validation

    /// Validate that a bundle URL is on an allowed domain.
    /// Production: *.bluebillywig.com only (HTTPS required).
    /// Development: localhost/127.0.0.1 with http: or https:.
    public static func isValidBundleUrl(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString),
              let scheme = url.scheme,
              let host = url.host else {
            return false
        }

        // Allow localhost for development
        if host == "localhost" || host == "127.0.0.1" || host == "10.0.2.2" {
            return scheme == "http" || scheme == "https"
        }

        // Production: only bluebillywig.com domains with HTTPS
        return scheme == "https"
            && (host == "bluebillywig.com" || host.hasSuffix(".bluebillywig.com"))
    }

    // MARK: - Safe Value Serialization

    /// Safely serialize a value for JavaScript injection.
    /// Uses JSONSerialization to prevent XSS from malicious input.
    static func safeJSValue(_ value: Any?) -> String {
        guard let value = value else {
            return "null"
        }

        if let boolVal = value as? Bool {
            return boolVal ? "true" : "false"
        }

        if let number = value as? NSNumber {
            return number.stringValue
        }

        if let string = value as? String {
            // Use JSONSerialization to properly escape the string
            if let data = try? JSONSerialization.data(withJSONObject: [string], options: .fragmentsAllowed),
               let jsonArray = String(data: data, encoding: .utf8) {
                // jsonArray is ["escaped string"], extract just the string part
                let trimmed = jsonArray.dropFirst(1).dropLast(1) // remove [ and ]
                return String(trimmed).replacingOccurrences(of: "</", with: "<\\/")
            }
            // Fallback: manual escaping
            let escaped = string
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "</", with: "<\\/")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "\\r")
                .replacingOccurrences(of: "\t", with: "\\t")
            return "\"\(escaped)\""
        }

        // For arrays/dicts, use JSONSerialization
        if JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value),
           let json = String(data: data, encoding: .utf8) {
            return json
        }

        return "null"
    }
}
