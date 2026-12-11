// swift-tools-version:5.9
import PackageDescription

// Complete concurrency checking, so the library stays clean under the Swift 6 language mode.
let strict: [SwiftSetting] = [.enableExperimentalFeature("StrictConcurrency")]

let package = Package(
    name: "OpenMangaChapter",
    platforms: [.iOS(.v15), .macOS(.v12), .visionOS(.v1)],
    products: [
        // Reading, validating, writing, layout and furigana. Foundation only; builds on Linux too.
        .library(name: "OMC", targets: ["OMC"]),
        // CoreGraphics / CoreText rendering, embedded fonts and a SwiftUI page view (Apple platforms).
        .library(name: "OMCUI", targets: ["OMCUI"]),
    ],
    targets: [
        .target(name: "OMC", swiftSettings: strict),
        .target(name: "OMCUI", dependencies: ["OMC"], swiftSettings: strict),
        .testTarget(name: "OMCTests", dependencies: ["OMC"], resources: [.copy("Golden")], swiftSettings: strict),
        .testTarget(name: "OMCUITests", dependencies: ["OMC", "OMCUI"], swiftSettings: strict),
    ]
)
