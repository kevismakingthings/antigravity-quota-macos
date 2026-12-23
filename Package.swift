// swift-tools-version: 6.0
import PackageDescription

var products: [Product] = [.library(name: "AntigravityQuotaCore", targets: ["AntigravityQuotaCore"])]
var targets: [Target] = [
    .target(name: "AntigravityQuotaCore"),
    .testTarget(name: "AntigravityQuotaCoreTests", dependencies: ["AntigravityQuotaCore"]),
    .executableTarget(name: "antigravity-quota-helper", dependencies: ["AntigravityQuotaCore"], path: "Sources/AntigravityQuotaHelper"),
]

#if os(macOS)
products.append(.library(name: "AntigravityQuotaUI", targets: ["AntigravityQuotaUI"]))
targets += [
    .target(name: "AntigravityQuotaUI", dependencies: ["AntigravityQuotaCore"]),
    // The same sources Xcode builds, so the app also builds with only the Command Line Tools.
    .executableTarget(name: "AntigravityQuota", dependencies: ["AntigravityQuotaCore", "AntigravityQuotaUI"], path: "App",
                      exclude: ["Info.plist", "AntigravityQuota.entitlements"]),
]
#endif

let package = Package(name: "AntigravityQuota", platforms: [.macOS(.v14)], products: products, targets: targets)
