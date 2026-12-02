// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Ease",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "Ease",
            path: "Sources/Ease",
            linkerSettings: [
                .linkedFramework("CoreMediaIO"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
