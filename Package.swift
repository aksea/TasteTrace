// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TasteTrace",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14), .iOS(.v17)],
    targets: [
        .executableTarget(name: "TasteTrace", path: "App", resources: [
            .process("en.lproj"), .process("zh-Hans.lproj"),
            .process("Stickers"), .process("Samples"), .copy("Models"),
            .copy("../Assets.xcassets/AppIcon.appiconset/TasteTrace.png")
        ]),
        .testTarget(name: "TasteTraceTests", dependencies: ["TasteTrace"], path: "Tests")
    ]
)
