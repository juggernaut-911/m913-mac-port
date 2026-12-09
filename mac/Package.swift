// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "M913Port",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "M913Port", targets: ["M913Port"]),
        .library(name: "M913Kit", targets: ["M913Kit"]),
    ],
    targets: [
        .target(name: "M913Kit"),
        .executableTarget(name: "M913Port", dependencies: ["M913Kit"]),
        .testTarget(name: "M913KitTests", dependencies: ["M913Kit"]),
    ]
)
