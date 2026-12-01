// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Annona",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Annona", targets: ["Annona"])
    ],
    targets: [
        .executableTarget(
            name: "Annona",
            path: "Sources/Annona"
        ),
        .testTarget(
            name: "AnnonaTests",
            dependencies: ["Annona"],
            path: "Tests/AnnonaTests",
            resources: [.copy("Fixtures")]
        )
    ],
    // 保持 Swift 5 语言模式：升到 Swift 6 严格并发会牵动大量代码，
    // 这次只需要 macOS 15 的平台声明，不需要改语言模式。
    swiftLanguageModes: [.v5]
)
