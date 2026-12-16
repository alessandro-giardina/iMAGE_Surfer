// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Catalog",
  platforms: [.macOS(.v15)],
  products: [
    .library(name: "Catalog", targets: ["Catalog"])
  ],
  targets: [
    .target(
      name: "Catalog",
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
    .testTarget(
      name: "CatalogTests",
      dependencies: ["Catalog"],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
