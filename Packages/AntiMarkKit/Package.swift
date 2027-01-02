// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AntiMarkKit",
    platforms: [
        .macOS("26.0"),
        .iOS("26.0")
    ],
    products: [
        .library(
            name: "CoreMarkdown",
            targets: ["CoreMarkdown"]
        ),
        .library(
            name: "DocumentIO",
            targets: ["DocumentIO"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.5.0")
    ],
    targets: [
        .target(
            name: "CoreMarkdown",
            dependencies: [
                .product(name: "Markdown", package: "swift-markdown")
            ],
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .target(
            name: "DocumentIO",
            dependencies: [],
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .testTarget(
            name: "CoreMarkdownTests",
            dependencies: ["CoreMarkdown"]
        ),
        .testTarget(
            name: "DocumentIOTests",
            dependencies: ["DocumentIO", "CoreMarkdown"]
        )
    ]
)
