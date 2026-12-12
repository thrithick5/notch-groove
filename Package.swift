// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NotchGroove",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "NotchGroove", targets: ["NotchGroove"])
    ],
    targets: [
        .executableTarget(
            name: "NotchGroove",
            path: "Sources/Needle",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("EventKit"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Accelerate"),
                .linkedFramework("Vision"),
                .linkedFramework("IOKit"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
