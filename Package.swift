// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Sada",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SadaCore"),
        .executableTarget(name: "Sada", dependencies: ["SadaCore"]),
        .testTarget(name: "SadaCoreTests", dependencies: ["SadaCore"]),
    ]
)
