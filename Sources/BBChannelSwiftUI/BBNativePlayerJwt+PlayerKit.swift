#if canImport(BBNativePlayerKit_SwiftUI) && canImport(bbnativeshared)
import bbnativeshared

extension BBNativePlayerJwt {
    /// ``failedChangeForState(_:error:playing:adPlaying:)`` for the player kit's state
    /// type, so a caller can't pass the wrong sentinel cases. In its own file: importing
    /// `bbnativeshared` next to SwiftUI makes an unqualified `State` ambiguous.
    static func failedChange(for state: bbnativeshared.State?, adPlaying: Bool) -> Bool? {
        failedChangeForState(state, error: bbnativeshared.State.error, playing: bbnativeshared.State.playing, adPlaying: adPlaying)
    }
}
#endif
