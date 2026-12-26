// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TasteTrace",
    platforms: [.macOS(.v14), .iOS(.v17)],
    targets: [
        .executableTarget(name: "TasteTrace", path: "App", resources: [.process("Samples"), .process("Stickers")]),
        .testTarget(name: "TasteTraceTests", dependencies: ["TasteTrace"], path: "Tests")
    ]
)
