// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Nesos",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Nesos",
            path: "Sources/Nesos"
        )
    ]
)
