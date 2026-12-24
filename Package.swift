// swift-tools-version:6.0
import PackageDescription
let package = Package(
    name: "groat-app", platforms: [.macOS(.v15)],
    targets: [
        .target(name: "GroatCore", swiftSettings: [.unsafeFlags(["-Ounchecked"], .when(configuration: .release))], linkerSettings: [.linkedFramework("Accelerate"), .linkedFramework("Security")]),
        .executableTarget(name: "Groat", dependencies: ["GroatCore"]),
        .executableTarget(name: "groattest", dependencies: ["GroatCore"]),
    ], swiftLanguageModes: [.v5])
