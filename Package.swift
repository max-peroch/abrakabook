// swift-tools-version:5.7
import PackageDescription

// `swift build` / `swift test` for development and the IDE. The distributable .app (universal binary,
// bundle layout, signing) is produced by build.sh / package.sh.
let package = Package(
    name: "Abrakabook",
    platforms: [.macOS(.v12)],
    targets: [
        .executableTarget(name: "Abrakabook", path: "Sources"),
        .testTarget(name: "AbrakabookTests", dependencies: ["Abrakabook"], path: "Tests"),
    ]
)
