// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AnfDeviceSDK",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "AnfDeviceSDK", targets: ["AnfDeviceSDK"]),
    ],
    targets: [
        .target(
            name: "AnfCore",
            path: "swift/Sources/AnfCore",
            publicHeadersPath: "include"
        ),
        .target(
            name: "AnfDeviceSDK",
            dependencies: ["AnfCore"],
            path: "swift/Sources/AnfDeviceSDK"
        ),
    ]
)
