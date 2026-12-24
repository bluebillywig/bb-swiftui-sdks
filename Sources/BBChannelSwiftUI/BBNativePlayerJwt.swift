import Combine
import Foundation
import os.log

private let jwtLog = Logger(subsystem: "com.bluebillywig.bbchannel", category: "BBNativePlayerJwt")

/// Carries the channel JWT to the native player on its jsonUrl, and decides when the
/// inline player must be rebuilt for it.
///
/// Temporary until the native SDKs send the token themselves (ADO 20857); may be
/// removed then. SPI (`@_spi(BBNativePlayerJwt)`), not plain public API, so that removal
/// only affects apps that opted in with `@_spi(BBNativePlayerJwt) import BBChannelSwiftUI`
/// (an app hosting its own player view next to the channel).
@_spi(BBNativePlayerJwt)
public enum BBNativePlayerJwt {
    /// Appends `jwt=<token>` to a player jsonUrl so the embed request carries it.
    /// cp-gatekeeper accepts the token as a `jwt` query param; the native SDK keeps
    /// the query string of the jsonUrl a player is created with, but doesn't send
    /// the `jwt` option on the content requests it makes itself (it only hands it
    /// to the content-protection overlay).
    ///
    /// A protocol-relative `//host/…` jsonUrl is normalised to `https:` first, and
    /// the normalised URL is what comes back. No `jwt` param is added when there is
    /// no token, the URL already has one, or it is not a Blue Billywig origin
    /// (`isBbOrigin`) — tokens never go to other hosts; that last case is logged once,
    /// because it looks exactly like the SharedSecret failure this exists to fix.
    public static func withJwtQuery(_ jsonUrl: String, _ jwt: String?) -> String {
        let url = normalise(jsonUrl)
        guard let jwt, !jwt.isEmpty else { return url }
        guard isBbOrigin(url) else {
            if !warnedJwtWithheld.swap(true) {
                jwtLog.warning("JWT not added to a non-Blue Billywig player URL: \(url, privacy: .public)")
            }
            return url
        }
        guard let encoded = jwt.addingPercentEncoding(withAllowedCharacters: jwtAllowedCharacters) else { return url }
        let hash = url.firstIndex(of: "#") ?? url.endIndex
        let base = url[..<hash]
        let fragment = url[hash...]
        let query: Substring? = base.firstIndex(of: "?").map { base[base.index(after: $0)...] }
        if let query, query.split(separator: "&").contains(where: { $0.split(separator: "=", maxSplits: 1).first == "jwt" }) {
            return url
        }
        return "\(base)\(query == nil ? "?" : "&")jwt=\(encoded)\(fragment)"
    }

    /// The JWT for a native player hosted next to `channelVM`: the value last passed
    /// to `BBChannelViewModel.setJwt(_:)` (`nil` after `setJwt(nil)`), else `fallback`
    /// (normally `options.jwt`). Empty counts as none.
    @MainActor
    public static func playerJwt(_ channelVM: BBChannelViewModel, fallback: String?) -> String? {
        channelVM.playerJwt(fallback: fallback)
    }

    /// The `jwt` player option for `jsonUrl`: `jwt`, but only for a Blue Billywig origin —
    /// the same gate as ``withJwtQuery(_:_:)``, so the option and the query param agree.
    public static func playerOptionJwt(_ jsonUrl: String, _ jwt: String?) -> String? {
        guard let jwt, !jwt.isEmpty, isBbOrigin(normalise(jsonUrl)) else { return nil }
        return jwt
    }

    /// How a player event moves the "failed" flag behind the failed-player rebuild,
    /// with one rule on all four SDKs: an `error` → `true`; `playing` of the main
    /// content → `false`; playing while an ad plays (`adPlaying`: a postroll after a
    /// failed clip is no recovery) or anything else → `nil` (leave the flag). Callers
    /// write only a non-nil result: writing back a value captured earlier could undo a
    /// change made in the same update (the kit posts the error and the state in
    /// separate main-queue hops). An error wins over playback. Same as RN/Flutter
    /// `failedChange` and Compose `BBNativePlayerJwt.failedChange` (same table rows).
    public static func failedChange(error: Bool, playing: Bool, adPlaying: Bool) -> Bool? {
        if error { return true }
        if playing, !adPlaying { return false }
        return nil
    }

    /// ``failedChange(error:playing:adPlaying:)`` for a player state: `error` is the
    /// error case, `playing` the playback case (the state carries both edges; the kit
    /// keeps `isPlaying` true through an error). Generic so it is testable without the
    /// kit; the kit-typed overload (`failedChange(for:adPlaying:)`, in
    /// `BBNativePlayerJwt+PlayerKit.swift`) passes the kit's `State.error` / `State.playing`.
    public static func failedChangeForState<S: Equatable>(_ state: S?, error: S, playing: S, adPlaying: Bool) -> Bool? {
        failedChange(error: state == error, playing: state == playing, adPlaying: adPlaying)
    }

    private static func normalise(_ jsonUrl: String) -> String {
        jsonUrl.hasPrefix("//") ? "https:\(jsonUrl)" : jsonUrl
    }

    /// Fires on every `channelVM.setJwt(_:)` (and once on subscription); read the new
    /// token with ``playerJwt(_:fallback:)`` in the handler — it is already current.
    /// The same publisher value each time, so
    /// `.onReceive(BBNativePlayerJwt.playerJwtChanges(vm))` subscribes once.
    @MainActor
    public static func playerJwtChanges(_ channelVM: BBChannelViewModel) -> Published<Int>.Publisher {
        channelVM.$runtimeJwtChanges
    }

    /// What to do with the inline player when the effective JWT changes.
    public enum TokenChange: Equatable, Sendable {
        /// Same token: nothing.
        case noAction
        /// No inline player mounted: just remember the token for the next one.
        case record
        /// Rebuild the shown player now (see ``decideTokenChange(jwt:playerJwt:playerMounted:playerShown:playerFailed:isCasting:)``).
        case rebuildNow
        /// Don't interrupt: the player keeps playing with the token it was built with and
        /// is stale. A clip switch or a reopen after Back rebuilds it (``decidePlayerLoad``).
        case deferRebuild
    }

    /// Pure reaction to a JWT change (setJwt, a new options.jwt). Rebuilding restarts the
    /// clip (preroll again, a cast ends), so a shown player that isn't casting is rebuilt
    /// now only when there is no playback to lose:
    /// - it was built WITHOUT a token (login after mount): a protected clip fails without
    ///   it. Trade-off: a public clip that plays fine without a token also restarts at 0;
    ///   there is no reliable "needs a token" signal to tell them apart.
    /// - it failed (`playerFailed`: it reported an error and hasn't played since, e.g.
    ///   an expired token that ended on embed_failed).
    ///
    /// `isCasting`: the player kit's `BBPlayerState.isCasting` can't fail and has no
    /// unknown answer; it says `false` when no player view is bound (can't cast), the
    /// same "no player → not casting" rule as RN/Flutter/Compose. RN/Flutter also treat
    /// an unknown answer or a failed check as casting, Compose a thrown exception; none
    /// of those can happen here.
    /// A refresh or logout on a playing clip is deferred.
    public static func decideTokenChange(
        jwt: String?,
        playerJwt: String?,
        playerMounted: Bool,
        playerShown: Bool,
        playerFailed: Bool,
        isCasting: Bool
    ) -> TokenChange {
        if jwt == playerJwt { return .noAction }
        if !playerMounted { return .record }
        if playerShown, !isCasting, playerJwt == nil || playerFailed { return .rebuildNow }
        return .deferRebuild
    }

    /// How a detail-page play is loaded into the inline player.
    public enum LoadAction: Equatable, Sendable {
        /// Tear the player down and create a new one on the jwt-carrying jsonUrl.
        case rebuild
        /// Load the new clip into the existing player (by content ID, with playlist context).
        case loadInPlace
        /// Same clip, shown or still loaded: resume.
        case resume
        /// Same clip, hidden and unloaded, no JWT: nothing (unchanged pre-JWT behaviour).
        case noAction
    }

    /// Pure load decision for a detail-page play of `newUrl`.
    ///
    /// - The shown clip (`wasVisible`, same URL) is resumed, even with a stale token: a
    ///   rebuild would restart it. Exception: it failed (`playerFailed`) and the token
    ///   changed — then only a rebuild can retry it.
    /// - A hidden player that still has the clip loaded (`keptLoaded`: its hide didn't
    ///   unload it, like this SDK's or RN's hidePlayer while casting) is
    ///   resumed, unless its token differs from the effective one: then it is rebuilt.
    /// - Otherwise, with a JWT (or a stale one) the player is rebuilt instead of loading in
    ///   place: the native SDK doesn't send the jwt option on the content requests it makes
    ///   itself (content-ID loads included), so protected content would fail; only the
    ///   jsonUrl a player is created with carries the token. That covers a new clip and the
    ///   same clip reopened after Back when hiding unloaded it (this SDK's hidePlayer
    ///   does, unless casting).
    /// Never rebuilds a same-clip player that is casting.
    public static func decidePlayerLoad(
        prevUrl: String?,
        newUrl: String,
        wasVisible: Bool,
        keptLoaded: Bool,
        jwt: String?,
        playerJwt: String?,
        playerFailed: Bool,
        isCasting: Bool
    ) -> LoadAction {
        let sameClip = prevUrl == newUrl
        let stale = jwt != playerJwt
        if sameClip, wasVisible { return stale && playerFailed && !isCasting ? .rebuild : .resume }
        if sameClip, keptLoaded { return stale && !isCasting ? .rebuild : .resume }
        if jwt != nil || playerJwt != nil { return .rebuild }
        return sameClip ? .noAction : .loadInPlace
    }
}

/// Set once `withJwtQuery` logged a withheld token (log once).
private let warnedJwtWithheld = OnceFlag()

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    /// Sets the flag; returns the previous value.
    func swap(_ new: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let old = value
        value = new
        return old
    }
}

private let jwtAllowedCharacters: CharacterSet = {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return allowed
}()

/// Whether `url` is a Blue Billywig origin that may receive the JWT: `*.bluebillywig.com`
/// and `*.bbvms.com` over HTTPS, plus localhost/127.0.0.1/10.0.2.2 for dev.
///
/// Allowlist copies — keep all in sync:
/// - web: `src/util/auth-tokens.ts` `isBbAuthOrigin`
/// - React Native: `native/sdk/src/utils/index.ts` `isValidChannelUrl`
/// - Flutter: `native-flutter/bb_channel/lib/src/bb_utils.dart` `isValidChannelUrl`
/// - Compose: `native-compose/BBChannelCompose/src/main/kotlin/com/bluebillywig/bbchannel/compose/BBNativePlayerJwt.kt` `isBbOrigin`
/// - SwiftUI: this function
func isBbOrigin(_ url: String) -> Bool {
    guard let comps = URLComponents(string: url), let host = comps.host?.lowercased() else { return false }
    let scheme = comps.scheme?.lowercased()
    if host == "localhost" || host == "127.0.0.1" || host == "10.0.2.2" { return scheme == "http" || scheme == "https" }
    guard scheme == "https" else { return false }
    return host == "bluebillywig.com" || host.hasSuffix(".bluebillywig.com")
        || host == "bbvms.com" || host.hasSuffix(".bbvms.com")
}

/// The JWT for the native player: `runtime` when `BBChannelViewModel.setJwt(_:)` was
/// called (`.some(nil)` after `setJwt(nil)`, which clears the token), otherwise
/// `fallback` (`options.jwt`). An empty string counts as no token.
func resolvePlayerJwt(runtime: String??, fallback: String?) -> String? {
    let jwt: String?
    if let runtime { jwt = runtime } else { jwt = fallback }
    guard let jwt, !jwt.isEmpty else { return nil }
    return jwt
}
