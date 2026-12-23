// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AntigravityQuota",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AntigravityQuotaCore", targets: ["AntigravityQuotaCore"]),
    ],
    targets: [
        .target(name: "AntigravityQuotaCore"),
        .testTarget(name: "AntigravityQuotaCoreTests", dependencies: ["AntigravityQuotaCore"]),
    ]
)
