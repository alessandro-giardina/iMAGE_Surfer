// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Thumbnails",
  platforms: [.macOS(.v15)],
  products: [
    .library(name: "Thumbnails", targets: ["Thumbnails"])
  ],
  targets: [
    .target(
      name: "Thumbnails",
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
    .testTarget(
      name: "ThumbnailsTests",
      dependencies: ["Thumbnails"],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
