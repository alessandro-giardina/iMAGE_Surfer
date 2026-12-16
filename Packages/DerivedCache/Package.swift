// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "DerivedCache",
  platforms: [.macOS(.v15)],
  products: [
    .library(name: "DerivedCache", targets: ["DerivedCache"])
  ],
  targets: [
    .target(
      name: "DerivedCache",
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
    .testTarget(
      name: "DerivedCacheTests",
      dependencies: ["DerivedCache"],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
