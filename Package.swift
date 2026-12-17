// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SeebFlowsWithWeather",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "SeebFlowsWithWeather",
            path: "Sources/SeebFlowsWithWeather"
        ),
    ]
)
