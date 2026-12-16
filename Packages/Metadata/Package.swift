// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Metadata",
  platforms: [.macOS(.v15)],
  products: [
    .library(name: "Metadata", targets: ["Metadata"])
  ],
  targets: [
    .target(
      name: "Metadata",
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
    .testTarget(
      name: "MetadataTests",
      dependencies: ["Metadata"],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
