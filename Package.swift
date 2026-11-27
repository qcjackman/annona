// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Annona",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Annona", targets: ["Annona"])
    ],
    targets: [
        .executableTarget(
            name: "Annona",
            path: "Sources/Annona"
        )
    ]
)
