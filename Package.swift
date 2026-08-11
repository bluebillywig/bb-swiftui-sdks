// swift-tools-version: 5.9
//
// Blue Billywig SwiftUI SDKs.
//
// GENERATED DISTRIBUTION REPO — DO NOT EDIT SOURCES HERE. Everything under Sources/ is
// synced by CI from the repo that owns it; edits made here are overwritten on the next
// release. Fix the source in its home repo instead:
//
//   Sources/BBNativePlayerKit-SwiftUI  <-  bluebillywig/bbnativeplayerkit-swift
//                                          bbnativeplayerkit-swift/BBNativePlayerKit-SwiftUI/
//   Sources/BBChannelSwiftUI           <-  bluebillywig/channel
//                                          native-swiftui/BBChannelSwiftUI/Sources/BBChannelSwiftUI/
//
// WHY THIS REPO EXISTS: both source repos are private, and SPM has no registry — a Swift
// package IS a git repo, so a package can only be consumed externally if its repo is
// reachable. This is the same private-source/public-distribution split the player already
// uses (bbnativeplayerkit-swift -> bbnativeplayerkit-cocoapod), applied to the SwiftUI
// wrappers. Only wrapper source is published here; nothing else from either repo.
//
// PLATFORM: iOS 17. The wrappers use `import Observation` with no availability guards.
// Both products share that floor, which is why they can live in one package — SPM platform
// requirements are package-wide, not per-target. (This is also why these wrappers cannot be
// folded into the iOS-14 bbnativeplayerkit-cocoapod package.)
import PackageDescription

let package = Package(
    name: "BlueBillywigSwiftUI",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "BBNativePlayerKit-SwiftUI", targets: ["BBNativePlayerKit-SwiftUI"]),
        .library(name: "BBChannelSwiftUI", targets: ["BBChannelSwiftUI"]),
    ],
    dependencies: [
        // FLOOR-AND-FOLLOW, NEVER PIN — and never stamp a release version in here.
        //
        // The floor names the *major line* only. It is a compatibility statement ("this
        // works against 8.x"), not a release version, and it never changes at release time:
        // `from: "8.0.0"` means `>=8.0.0 <9.0.0`, and SPM resolves the highest matching tag,
        // so a consumer always gets the current 8.x native SDK. The release pipeline that
        // syncs Sources/ and tags this repo deliberately does NOT rewrite these lines.
        //
        // SPM permits nothing looser: a tagged package may not depend on a branch or a
        // revision ("package is required using a stable-version but it depends on an
        // unstable-version package"), so some version requirement is unavoidable here. A
        // major-line floor is the minimum SPM will accept. Do not narrow it to a minor or
        // to `exact:` — that reintroduces the iOS/Android skew this rule exists to prevent.
        .package(url: "https://github.com/bluebillywig/bbnativeplayerkit-cocoapod.git", from: "8.0.0"),
        .package(url: "https://github.com/bluebillywig/bbnativeshared-cocoapod.git", from: "8.0.0"),
    ],
    targets: [
        .target(
            name: "BBNativePlayerKit-SwiftUI",
            dependencies: [
                // `import BBNativePlayerKit` comes from the player product, `import
                // bbnativeshared` from the shared product. `import GoogleCast` resolves
                // through the player xcframework's own link closure and is deliberately not
                // declared — no GoogleCast package is resolved.
                .product(name: "BlueBillywigNativePlayerKit-iOS", package: "bbnativeplayerkit-cocoapod"),
                .product(name: "BlueBillywigNativeShared-iOS", package: "bbnativeshared-cocoapod"),
            ]
        ),
        .target(
            name: "BBChannelSwiftUI",
            dependencies: [
                // BBChannelWithPlayerView imports BBNativePlayerKit + BBNativePlayerKit_SwiftUI.
                // SwiftPM maps `-` to `_` in module names, so the target below satisfies the
                // latter import.
                .target(name: "BBNativePlayerKit-SwiftUI"),
                .product(name: "BlueBillywigNativePlayerKit-iOS", package: "bbnativeplayerkit-cocoapod"),
            ]
        ),
    ]
)
