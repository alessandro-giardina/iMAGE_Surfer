// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Access",
  platforms: [.macOS(.v15)],
  products: [
    .library(name: "Access", targets: ["Access"])
  ],
  targets: [
    .target(
      name: "Access",
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
    .testTarget(
      name: "AccessTests",
      dependencies: ["Access"],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
