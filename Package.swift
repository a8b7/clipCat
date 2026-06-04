// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ClipCat",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "ClipCat", targets: ["ClipCat"]),
    ],
    targets: [
        .executableTarget(
            name: "ClipCat",
            path: "ClipCat",
            exclude: [
                "Info.plist",
                "ClipCat.entitlements",
            ],
            resources: [
                .process("Assets.xcassets"),
            ]
        ),
    ]
)
