// swift-tools-version:5.9
// The package exists so the color math can be unit-tested with `swift test`.
// The color picker bundle itself is built by scripts/build.sh, because
// SwiftPM can't produce a loadable .colorPicker bundle.
import PackageDescription

let package = Package(
    name: "OKLCHPicker",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "OKLCHCore", targets: ["OKLCHCore"]),
    ],
    targets: [
        .target(name: "OKLCHCore", path: "Sources/OKLCHCore"),
        .testTarget(name: "OKLCHCoreTests", dependencies: ["OKLCHCore"], path: "Tests/OKLCHCoreTests"),
    ]
)
