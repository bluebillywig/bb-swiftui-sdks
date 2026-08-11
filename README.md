# Blue Billywig SwiftUI SDKs

SwiftUI wrappers for the Blue Billywig native player and channel, distributed as a Swift
Package Manager package.

Two products:

| Product | Module | What it gives you |
|---------|--------|-------------------|
| `BBNativePlayerKit-SwiftUI` | `BBNativePlayerKit_SwiftUI` | SwiftUI views over the native player: `BBNativePlayerView`, `BBNativeRendererView`, `BBNativeShortsView`, with observable state and options types |
| `BBChannelSwiftUI` | `BBChannelSwiftUI` | SwiftUI views for a Blue Billywig channel: `BBChannelView`, and `BBChannelWithPlayerView` for a channel with an attached native player |

## Requirements

- iOS 17 or later. The wrappers use `import Observation` without availability guards.
- Xcode 15 or later (swift-tools 5.9).

If you need iOS 14–16, use the UIKit player directly via
[`bbnativeplayerkit-cocoapod`](https://github.com/bluebillywig/bbnativeplayerkit-cocoapod),
which these wrappers are built on.

## Installation

In Xcode: **File → Add Package Dependencies…** and enter

```
https://github.com/bluebillywig/bb-swiftui-sdks.git
```

Or in a `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/bluebillywig/bb-swiftui-sdks.git", from: "8.0.0"),
],
targets: [
    .target(
        name: "YourApp",
        dependencies: [
            .product(name: "BBChannelSwiftUI", package: "bb-swiftui-sdks"),
            // and/or:
            .product(name: "BBNativePlayerKit-SwiftUI", package: "bb-swiftui-sdks"),
        ]
    ),
]
```

`BBChannelSwiftUI` depends on `BBNativePlayerKit-SwiftUI`, so adding the channel product
pulls the player wrapper in automatically.

### Versioning

Releases follow the Blue Billywig platform version (`8.56.0`, `8.57.0`, …), matching the
tags on `bbnativeplayerkit-cocoapod`. A `from:` requirement on the major line is
recommended: the native player and shared library are themselves resolved on a major-line
floor, so a build always picks up the current 8.x native SDK and the iOS and Android sides
of your app cannot drift apart.

## Usage

```swift
import SwiftUI
import BBChannelSwiftUI

struct ContentView: View {
    var body: some View {
        BBChannelView(channelUrl: "https://demo.bbvms.com/ch/1152.json")
    }
}
```

For a channel with an attached player, use `BBChannelWithPlayerView`. For the player on its
own:

```swift
import SwiftUI
import BBNativePlayerKit_SwiftUI

struct PlayerView: View {
    var body: some View {
        BBNativePlayerView(options: BBPlayerOptions(/* … */))
    }
}
```

## Contributing

**Do not open pull requests against this repository.** It is a generated distribution repo:
everything under `Sources/` is synced by CI from the repository that owns it, and any commit
made here is overwritten on the next release.

| Path | Source of truth |
|------|-----------------|
| `Sources/BBNativePlayerKit-SwiftUI` | `bluebillywig/bbnativeplayerkit-swift` → `bbnativeplayerkit-swift/BBNativePlayerKit-SwiftUI/` |
| `Sources/BBChannelSwiftUI` | `bluebillywig/channel` → `native-swiftui/BBChannelSwiftUI/Sources/BBChannelSwiftUI/` |

Both source repositories are private. This repository exists because Swift Package Manager
has no package registry — a Swift package *is* a git repository, so a package can only be
consumed externally if its repository is reachable. It mirrors the split the UIKit player
already uses (private `bbnativeplayerkit-swift` → public `bbnativeplayerkit-cocoapod`).

Issues and support: <https://support.bluebillywig.com>

## License

MIT — see [LICENSE](LICENSE).
