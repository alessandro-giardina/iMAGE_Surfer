import Foundation
import Testing

@testable import ProbeKit

@Suite("Combinazione di primitive adottata")
struct IdentityCombinationTests {
  typealias S = SyntheticMatrix

  /// Una prova della riga 1 con 5 ripetizioni in cui sopravvivono le primitive date, sulla classe
  /// data (non la riga 5, che chiede anche la copia distinta).
  static func trial(_ index: Int, surviving: [Primitive], volumeClass: String = "apfs-local")
    -> MatrixTrial
  {
    let outcomes = Dictionary(uniqueKeysWithValues: surviving.map { ($0, Outcome.sopravvive) })
    return S.trial(
      row: 1, id: "T\(index)", volumeClass: volumeClass,
      (1...5).map { S.rep($0, outcomes) })
  }

  @Test("Ci sono 15 sottoinsiemi non vuoti, distinti, nessuno con volumeUuid")
  func fifteenSubsetsWithoutVolumeUuid() {
    let subsets = IdentityCombination.allSubsets
    #expect(subsets.count == 15)
    #expect(Set(subsets).count == 15)
    #expect(!subsets.contains { $0.contains(Primitive.volumeUuid.rawValue) })
  }

  @Test("volumeUuid che sopravvive ovunque non entra mai nella combinazione")
  func volumeUuidIsNeverAdopted() {
    let trials =
      (0..<6).map { Self.trial($0, surviving: [.volumeUuid]) }
      + [Self.trial(6, surviving: [.volumeUuid, .fileId])]
    #expect(IdentityCombination.best(trials: trials) == ["fileId"])
    #expect(
      IdentityCombination.supportedCells(trials: trials, combination: ["fileId"]) == 1)
  }

  @Test("Se {fileId} dà 8 celle e {fileId, documentId} ne dà 9, vince la coppia")
  func largerCountWins() {
    var trials = (0..<8).map { Self.trial($0, surviving: [.fileId]) }
    trials.append(Self.trial(8, surviving: [.documentId]))
    trials.append(Self.trial(9, surviving: []))
    #expect(
      IdentityCombination.supportedCells(trials: trials, combination: ["fileId"]) == 8)
    #expect(
      IdentityCombination.supportedCells(trials: trials, combination: ["documentId", "fileId"])
        == 9)
    #expect(IdentityCombination.best(trials: trials) == ["documentId", "fileId"])
  }

  @Test("A parità di celle vince l'insieme più piccolo")
  func smallerSetWinsTies() {
    let trials =
      (0..<6).map { Self.trial($0, surviving: [.fileId, .bookmark, .volumeUuid]) }
      + [Self.trial(6, surviving: [.fileId])]
    #expect(IdentityCombination.best(trials: trials) == ["fileId"])
  }

  @Test("A parità di celle e di dimensione vince l'insieme senza documentId, poi l'ordine")
  func withoutDocumentIdWinsTies() {
    let trials = (0..<4).map { Self.trial($0, surviving: [.documentId, .resourceId]) }
    #expect(IdentityCombination.best(trials: trials) == ["resourceId"])
    let lexical = (0..<4).map { Self.trial($0, surviving: [.volumeUuid, .fileId]) }
    #expect(IdentityCombination.best(trials: lexical) == ["fileId"])
  }

  @Test("Le celle contano prova per classe, e senza prove la combinazione è vuota")
  func cellsArePerClass() {
    let trials = [
      Self.trial(0, surviving: [.bookmark], volumeClass: "apfs-local"),
      Self.trial(0, surviving: [.bookmark], volumeClass: "external-exfat"),
      Self.trial(1, surviving: [.fileId], volumeClass: "apfs-local"),
    ]
    #expect(IdentityCombination.supportedCells(trials: trials, combination: ["bookmark"]) == 2)
    #expect(IdentityCombination.best(trials: trials) == ["bookmark", "fileId"])
    #expect(IdentityCombination.best(trials: []) == [])
  }
}
