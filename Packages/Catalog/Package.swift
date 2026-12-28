// swift-tools-version: 6.0
import PackageDescription
let package = Package(
  name: "Catalog",
  platforms: [.macOS(.v15)],
  products: [
    .library(name: "Catalog", targets: ["Catalog"])
  ],
  dependencies: [
    .package(path: "../Access")
  ],
  targets: [
    .target(
      name: "Catalog",
      dependencies: ["Access"],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
    .testTarget(
      name: "CatalogTests",
      dependencies: ["Catalog", "Access"],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
