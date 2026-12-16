// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Work",
  platforms: [.macOS(.v15)],
  products: [
    .library(name: "Work", targets: ["Work"])
  ],
  targets: [
    .target(
      name: "Work",
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
    .testTarget(
      name: "WorkTests",
      dependencies: ["Work"],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
