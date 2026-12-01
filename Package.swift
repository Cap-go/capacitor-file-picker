// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CapgoCapacitorFilePicker",
    platforms: [.iOS(.v16)],
    products: [
        .library(
            name: "CapgoCapacitorFilePicker",
            targets: ["CapgoFilePickerPlugin"])
    ],
    dependencies: [
        .package(url: "https://github.com/ionic-team/capacitor.git", from: "9.0.0")
    ],
    targets: [
        .target(
            name: "CapgoFilePickerPlugin",
            dependencies: [
                .product(name: "Capacitor", package: "capacitor")
            ],
            path: "ios/Sources/CapgoFilePickerPlugin"),
        .testTarget(
            name: "CapgoFilePickerPluginTests",
            dependencies: ["CapgoFilePickerPlugin"],
            path: "ios/Tests/CapgoFilePickerPluginTests")
    ]
)
