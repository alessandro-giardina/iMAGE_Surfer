import Foundation
import Testing

@testable import ProbeKit

/// Il difetto osservato sul disco USB reale il 2026-12-01: la cartella `unplug/`, creata pochi
/// secondi prima dell'estrazione senza espulsione, mancava dopo il ricollegamento su APFS, e la
/// sonda scritta lì dentro faceva fallire `unplug-cycle`. Ora file, cartella e radice si portano
/// sul supporto prima dell'estrazione, e l'esito lo dichiara.
@Suite("Persistenza prima dell'estrazione senza espulsione")
struct UnplugPersistenceTests {
  @Test("F_FULLFSYNC riesce su file e cartelle esistenti e segnala un percorso mancante")
  func fullSyncReportsMissingPaths() throws {
    let directory = FileManager.default.temporaryDirectory.appending(
      path: "unplug-sync-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appending(path: "f.jpg", directoryHint: .notDirectory)
    try Data([1, 2, 3]).write(to: file)

    #expect(ManualTrials.fullSync([file, directory]))
    let missing = directory.appending(path: "assente", directoryHint: .isDirectory)
    #expect(!ManualTrials.fullSync([file, missing, directory]))
  }

  @Test("La nota dichiara la sincronizzazione e la presenza del file dopo il ricollegamento")
  func noteDeclaresPersistenceAndPresence() {
    #expect(
      ManualTrials.unplugNote(persisted: true, fileAfter: false)
        == "estrazione senza espulsione; persistito=F_FULLFSYNC; fileDopo=no")
    #expect(
      ManualTrials.unplugNote(persisted: false, fileAfter: true)
        == "estrazione senza espulsione; persistito=no; fileDopo=sì")
  }
}
