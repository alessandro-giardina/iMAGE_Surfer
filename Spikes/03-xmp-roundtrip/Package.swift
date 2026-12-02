// swift-tools-version:6.0
// Banco del cancello n°3 (US-003): protocollo di scrittura del sidecar XMP di ADR-013 (nome
// `foto.jpg.xmp`, scarto come `xmp:Label = Reject`, campi sconosciuti conservati), provato contro
// uno scrittore simulato coordinato e non coordinato. Materiale usa-e-getta sotto Spikes/: nessuna
// dipendenza esterna, nessun progetto Xcode, nessuna dipendenza da Spikes/01-scale-memory,
// Spikes/02-fsevents-identity o Spikes/04-crash-recovery, nessun riuso nel prodotto.
import Foundation
import PackageDescription

let strictSwift6: [SwiftSetting] = [.swiftLanguageMode(.v6)]

// Con i soli Command Line Tools (nessun Xcode), il sistema di build predefinito di
// SwiftPM 6.4 trova Testing.framework ma non passa al compilatore il percorso del
// plugin delle macro di Swift Testing (`@Test`, `#expect`), e la suite non compila.
// Il percorso viene aggiunto solo se esiste: con Xcode installato il flag è assente.
// Blocco copiato da Spikes/02-fsevents-identity/Package.swift, non importato.
let commandLineToolsTestingPlugins =
  "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
let testingMacroPluginSettings: [SwiftSetting] =
  FileManager.default.fileExists(atPath: commandLineToolsTestingPlugins)
  ? [.unsafeFlags(["-plugin-path", commandLineToolsTestingPlugins])]
  : []

let package = Package(
  name: "XMPRoundtripSpike",
  platforms: [.macOS(.v15)],
  targets: [
    .target(
      name: "XMPKit",
      swiftSettings: strictSwift6
    ),
    .executableTarget(
      name: "xmpbench",
      dependencies: ["XMPKit"],
      swiftSettings: strictSwift6
    ),
    .executableTarget(
      name: "xmpwriter",
      dependencies: ["XMPKit"],
      swiftSettings: strictSwift6
    ),
    .testTarget(
      name: "XMPKitTests",
      // `xmpbench` e `xmpwriter` sono dipendenze perché i test di integrazione eseguono i binari
      // reali: così `swift test` li ricostruisce insieme alla suite e non usa binari vecchi.
      dependencies: ["XMPKit", "xmpbench", "xmpwriter"],
      swiftSettings: strictSwift6 + testingMacroPluginSettings
    ),
  ]
)
