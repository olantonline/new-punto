// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NewPunto",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "PuntoCore", targets: ["PuntoCore"]),
        .executable(name: "NewPunto", targets: ["NewPunto"]),
        .executable(name: "PuntoCoreTestRunner", targets: ["PuntoCoreTestRunner"])
    ],
    targets: [
        .target(
            name: "PuntoCore",
            path: "Sources/PuntoCore",
            linkerSettings: [
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("Vision"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ImageIO")
            ]
        ),
        .executableTarget(
            name: "NewPunto",
            dependencies: ["PuntoCore"],
            path: "Sources/NewPunto",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Speech"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Vision"),
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("AVKit")
            ]
        ),
        .executableTarget(
            name: "PuntoCoreTestRunner",
            dependencies: ["PuntoCore"],
            path: "Sources/PuntoCoreTestRunner"
        )
    ]
)
