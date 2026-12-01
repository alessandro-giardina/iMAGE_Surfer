import Foundation

/// La combinazione di primitive adottata per ADR-011: la regola dichiarata nel piano prima della
/// misura (§ *Combinazione adottata*). Funzione pura: il piano fissa la regola, non la risposta.
///
/// Emendamento deciso con l'utente il 2026-11-29, prima della misura reale: le candidate sono le
/// sole primitive **per file**. `volumeUuid` sopravvive per costruzione a ogni operazione nello
/// stesso volume e non identifica alcun file; da solo farebbe risultare `supportato` righe in cui
/// nessuna identità del file è stata conservata. Resta misurato nella tabella di AC-2 come
/// qualificatore (con `fileId` forma `volume + inode`), ma non entra mai nella combinazione.
public enum IdentityCombination {
  /// Le primitive candidate: tutte tranne `volumeUuid`.
  public static let candidates: [Primitive] = Primitive.allCases.filter { $0 != .volumeUuid }

  /// Tutti i 15 sottoinsiemi non vuoti delle quattro primitive candidate, ciascuno come
  /// `Primitive.rawValue` in ordine lessicografico.
  public static var allSubsets: [[String]] {
    let primitives = candidates.map(\.rawValue)
    return (1..<(1 << primitives.count)).map { mask in
      primitives.indices.filter { mask & (1 << $0) != 0 }.map { primitives[$0] }.sorted()
    }
  }

  /// Il numero di celle (prova × classe, cioè ogni `MatrixTrial`) al livello `supportato` con
  /// `combination`.
  public static func supportedCells(trials: [MatrixTrial], combination: [String]) -> Int {
    trials.filter { MatrixRule.level(trial: $0, combination: combination) == MatrixRule.supported }
      .count
  }

  /// L'insieme minimo di primitive che massimizza le celle `supportato`.
  ///
  /// Enumera i 15 sottoinsiemi non vuoti delle candidate e sceglie quello con più celle `supportato`; a parità,
  /// quello con meno primitive; poi quello senza `documentId` (che richiede `UF_TRACKED`); poi il
  /// primo nell'ordine lessicografico, per determinismo.
  ///
  /// - Returns: le primitive come `Primitive.rawValue` in ordine lessicografico; vuoto se non c'è
  ///   alcuna prova della matrice.
  public static func best(trials: [MatrixTrial]) -> [String] {
    guard !trials.isEmpty else { return [] }
    let document = Primitive.documentId.rawValue
    let scored = allSubsets.map { ($0, supportedCells(trials: trials, combination: $0)) }
    return scored.min { lhs, rhs in
      if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
      if lhs.0.count != rhs.0.count { return lhs.0.count < rhs.0.count }
      let lhsDocument = lhs.0.contains(document)
      let rhsDocument = rhs.0.contains(document)
      if lhsDocument != rhsDocument { return !lhsDocument }
      return lhs.0.lexicographicallyPrecedes(rhs.0)
    }!.0
  }
}
