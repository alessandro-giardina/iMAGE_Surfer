// swift-tools-version:6.0
// Banco del cancello n°2 (US-002): quali primitive di identità dei file e quali eventi FSEvents
// reggono, per classe di volume, per confermare o emendare ADR-011 e ADR-012 e la matrice di
// FR-054. Materiale usa-e-getta sotto Spikes/: nessuna dipendenza esterna, nessun progetto Xcode,
// nessuna dipendenza da Spikes/01-scale-memory o Spikes/04-crash-recovery, nessun riuso nel
// prodotto.
import Foundation
import PackageDescription

let strictSwift6: [SwiftSetting] = [.swiftLanguageMode(.v6)]

// Con i soli Command Line Tools (nessun Xcode), il sistema di build predefinito di
// SwiftPM 6.4 trova Testing.framework ma non passa al compilatore il percorso del
// plugin delle macro di Swift Testing (`@Test`, `#expect`), e la suite non compila.
// Il percorso viene aggiunto solo se esiste: con Xcode installato il flag è assente.
// Blocco copiato da Spikes/04-crash-recovery/Package.swift, non importato.
let commandLineToolsTestingPlugins =
  "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
let testingMacroPluginSettings: [SwiftSetting] =
  FileManager.default.fileExists(atPath: commandLineToolsTestingPlugins)
  ? [.unsafeFlags(["-plugin-path", commandLineToolsTestingPlugins])]
  : []

let package = Package(
  name: "FSEventsIdentitySpike",
  platforms: [.macOS(.v15)],
  targets: [
    .target(
      name: "ProbeKit",
      swiftSettings: strictSwift6
    ),
    .executableTarget(
      name: "fsbench",
      dependencies: ["ProbeKit"],
      swiftSettings: strictSwift6
    ),
    .testTarget(
      name: "ProbeKitTests",
      // `fsbench` è una dipendenza perché i test sul binario reale lo eseguono: così
      // `swift test` lo ricostruisce insieme alla suite e non usa un binario vecchio.
      dependencies: ["ProbeKit", "fsbench"],
      swiftSettings: strictSwift6 + testingMacroPluginSettings
    ),
  ]
)
