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
            path: "Sources/Annona",
            // 菜单栏单色 Logo。开发期用 Bundle.module，打包 .app 时由 build-app.sh
            // 再复制一份到 Contents/Resources，供 Bundle.main 优先读取。
            resources: [.process("Resources")]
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
