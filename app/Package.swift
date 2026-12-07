// swift-tools-version:5.10
// Alpine Sync menu bar app. Built by scripts/build-app.sh into
// "Alpine Sync.app", which also contains the Rust binary `alpinesync`
// (daemon + CLI).
import PackageDescription

let package = Package(
    name: "AlpineSync",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "AlpineSync", path: "Sources/AlpineSync")
    ]
)
