import Foundation
import Testing

@testable import ProbeKit

/// Prove sintetiche della matrice per le regole pure.
enum SyntheticMatrix {
  /// Una ripetizione con gli esiti dati; le primitive non nominate sono `perso`.
  static func rep(
    _ rep: Int, sidecar: Bool = false, _ outcomes: [Primitive: Outcome] = [:],
    distinct: Bool? = nil
  ) -> MatrixRep {
    var primitives: [String: Outcome] = [:]
    for primitive in Primitive.allCases {
      primitives[primitive.rawValue] = outcomes[primitive] ?? .perso
    }
    return MatrixRep(
      rep: rep, primitives: primitives, sidecarAccanto: sidecar, distinctFromOriginal: distinct)
  }

  static func trial(
    row: Int, id: String, volumeClass: String = "apfs-local", _ reps: [MatrixRep]
  ) -> MatrixTrial {
    MatrixTrial(volumeClass: volumeClass, row: row, trialId: id, reps: reps)
  }
}

@Suite("Livello misurato di una riga della matrice")
struct MatrixRuleTests {
  typealias S = SyntheticMatrix
  static let fileId = [Primitive.fileId.rawValue]

  @Test("Regola 1: supportato se il sidecar è accanto in tutte le ripetizioni")
  func supportedBySidecar() {
    let trial = S.trial(row: 3, id: "M03-ext-move-pair", (1...5).map { S.rep($0, sidecar: true) })
    #expect(MatrixRule.level(trial: trial, combination: Self.fileId) == MatrixRule.supported)
  }

  @Test("Regola 1: supportato se una primitiva della combinazione sopravvive ovunque")
  func supportedByPrimitive() {
    let trial = S.trial(
      row: 6, id: "M06-ext-move-image-alone", (1...5).map { S.rep($0, [.fileId: .sopravvive]) })
    #expect(MatrixRule.level(trial: trial, combination: Self.fileId) == MatrixRule.supported)
    #expect(
      MatrixRule.level(trial: trial, combination: [Primitive.bookmark.rawValue])
        == MatrixRule.unsupported)
  }

  @Test("Regola 2: 4 ripetizioni dirette su 5 danno best-effort")
  func fourOfFiveIsBestEffort() {
    let reps = (1...4).map { S.rep($0, [.fileId: .sopravvive]) } + [S.rep(5)]
    let trial = S.trial(row: 4, id: "M04b-ext-safe-save-posix", reps)
    #expect(MatrixRule.level(trial: trial, combination: Self.fileId) == MatrixRule.bestEffort)
  }

  @Test("Regola 3: nessuna ripetizione diretta, o nessuna ripetizione, dà non supportato")
  func noDirectIsUnsupported() {
    let trial = S.trial(row: 8, id: "M08a-ext-modify-in-place", (1...5).map { S.rep($0) })
    #expect(MatrixRule.level(trial: trial, combination: Self.fileId) == MatrixRule.unsupported)
    let empty = S.trial(row: 8, id: "M08a-ext-modify-in-place", [])
    #expect(MatrixRule.level(trial: empty, combination: Self.fileId) == MatrixRule.unsupported)
  }

  @Test("M05 con la copia non distinta dall'originale non è supportato")
  func copyNotDistinctIsNotSupported() {
    let distinct = S.trial(
      row: 5, id: "M05-ext-copy-pair", (1...5).map { S.rep($0, sidecar: true, distinct: true) })
    #expect(MatrixRule.level(trial: distinct, combination: Self.fileId) == MatrixRule.supported)
    let same = S.trial(
      row: 5, id: "M05-ext-copy-pair", (1...5).map { S.rep($0, sidecar: true, distinct: false) })
    #expect(MatrixRule.level(trial: same, combination: Self.fileId) != MatrixRule.supported)
    let unknown = S.trial(
      row: 5, id: "M05-ext-copy-pair", (1...5).map { S.rep($0, sidecar: true) })
    #expect(MatrixRule.level(trial: unknown, combination: Self.fileId) != MatrixRule.supported)
  }

  @Test("Una primitiva non-disponibile non porta mai una riga a supportato (AC-7)")
  func unavailableNeverSupports() {
    let unavailable = (1...5).map { rep in
      S.rep(
        rep,
        Dictionary(uniqueKeysWithValues: Primitive.allCases.map { ($0, Outcome.nonDisponibile) }))
    }
    let trial = S.trial(
      row: 2, id: "M02-ext-rename-pair", volumeClass: "external-exfat", unavailable)
    for combination in IdentityCombination.allSubsets {
      #expect(MatrixRule.level(trial: trial, combination: combination) == MatrixRule.unsupported)
    }

    let mixed = S.trial(
      row: 2, id: "M02-ext-rename-pair", volumeClass: "external-exfat",
      (1...5).map { S.rep($0, [.fileId: .nonDisponibile, .bookmark: .sopravvive]) })
    for combination in IdentityCombination.allSubsets {
      let expected =
        combination.contains(Primitive.bookmark.rawValue)
        ? MatrixRule.supported : MatrixRule.unsupported
      #expect(MatrixRule.level(trial: mixed, combination: combination) == expected)
    }
  }

  @Test("Il livello del PRD per riga e il peggiore di due varianti")
  func prdLevelsAndWorst() {
    #expect((1...5).allSatisfy { MatrixRule.prdLevel(row: $0) == MatrixRule.supported })
    #expect((6...8).allSatisfy { MatrixRule.prdLevel(row: $0) == MatrixRule.unsupported })
    #expect(MatrixRule.prdLevel(row: 9) == MatrixRule.bestEffort)
    #expect(MatrixRule.prdLevel(row: 10) == MatrixRule.bestEffort)
    #expect(
      MatrixRule.worst([MatrixRule.supported, MatrixRule.bestEffort]) == MatrixRule.bestEffort)
    #expect(MatrixRule.worst([]) == nil)
  }
}
