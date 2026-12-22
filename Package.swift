// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MaxPlus",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/gonzalezreal/swift-markdown-ui.git", exact: "2.4.1"),
        .package(url: "https://github.com/mgriebling/SwiftMath.git", exact: "1.8.1")
    ],
    targets: [
        .executableTarget(
            name: "MaxPlus",
            dependencies: [
                .product(name: "MarkdownUI", package: "swift-markdown-ui")
            ]),
        .executableTarget(name: "FormulaRenderer", dependencies: [
            .product(name: "SwiftMath", package: "SwiftMath")
        ]),
        .testTarget(name: "MaxPlusTests", dependencies: ["MaxPlus"]),
    ]
)
