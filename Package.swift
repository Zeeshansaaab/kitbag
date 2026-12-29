// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Kitbag",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Kitbag",
            path: "Sources/Kitbag",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
