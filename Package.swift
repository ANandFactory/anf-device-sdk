// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AnfSDK",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "AnfSDK", targets: ["AnfSDK"]),
    ],
    targets: [
        .target(
            name: "AnfCore",
            path: "swift/Sources/AnfCore",
            publicHeadersPath: "include"
        ),
        .target(
            name: "AnfSDK",
            dependencies: ["AnfCore"],
            path: "swift/Sources/AnfSDK"
        ),
    ]
)
