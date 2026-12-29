// swift-tools-version: 6.0

import PackageDescription

/// The iOS side of `@turystack/native-reviewer`: the Review button over an app in development.
///
/// `NativeReviewerCore` is the contract and what is decided about a screen, without UIKit: its tests run on the Mac, with no simulator.
/// `NativeReviewer` reads the screen and draws the bar. All of it is under `#if DEBUG`: a release build gets a `start` that does nothing.
let package = Package(
    name: "NativeReviewer",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "NativeReviewer", targets: ["NativeReviewer"]),
    ],
    targets: [
        .target(name: "NativeReviewerCore"),
        .target(name: "NativeReviewer", dependencies: ["NativeReviewerCore"]),
        .testTarget(name: "NativeReviewerCoreTests", dependencies: ["NativeReviewerCore"]),
    ]
)
