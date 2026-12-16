// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StrongPassword",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "StrongPassword", targets: ["StrongPassword"])
    ],
    targets: [
        .executableTarget(
            name: "StrongPassword",
            linkerSettings: [
                .linkedFramework("Security")
            ]
        ),
        .testTarget(name: "StrongPasswordTests", dependencies: ["StrongPassword"])
    ]
)
