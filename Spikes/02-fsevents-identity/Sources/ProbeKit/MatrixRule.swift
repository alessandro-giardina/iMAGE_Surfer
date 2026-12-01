import Foundation

/// Il livello misurato di una prova della matrice di FR-054: la regola dichiarata nel piano prima
/// della misura (§ *Livello misurato di una riga*). Funzione pura.
public enum MatrixRule {
  /// I tre livelli, dal migliore al peggiore.
  public static let supported = "supportato"
  public static let bestEffort = "best-effort"
  public static let unsupported = "non supportato"

  /// Il livello di `trial` con la combinazione di primitive `combination`
  /// (`Primitive.rawValue`). Le regole si applicano in ordine:
  ///
  /// 1. **supportato** se in **tutte** le ripetizioni l'associazione è recuperabile per via
  ///    **diretta** (il sidecar è accanto all'immagine, oppure almeno una primitiva della
  ///    combinazione `sopravvive`) e, per M05 (riga 5), la copia ha in tutte le ripetizioni
  ///    identificatori distinti dall'originale;
  /// 2. **best-effort** se la via diretta riesce in almeno una ripetizione ma non in tutte;
  /// 3. **non supportato** altrimenti, anche senza ripetizioni.
  ///
  /// Una primitiva `non-disponibile` (o `perso`, o `non-applicabile`) non conta mai come via
  /// diretta (AC-7): conta solo `sopravvive`.
  public static func level(trial: MatrixTrial, combination: [String]) -> String {
    let direct = trial.reps.map { isDirect($0, combination: combination) }
    let allDirect = !direct.isEmpty && direct.allSatisfy { $0 }
    let anyDirect = direct.contains(true)
    let distinct = trial.row != 5 || trial.reps.allSatisfy { $0.distinctFromOriginal == true }
    if allDirect && distinct { return supported }
    if anyDirect && !allDirect { return bestEffort }
    return unsupported
  }

  /// Vero se la ripetizione recupera l'associazione per via diretta.
  public static func isDirect(_ rep: MatrixRep, combination: [String]) -> Bool {
    rep.sidecarAccanto || combination.contains { rep.primitives[$0] == .sopravvive }
  }

  /// Il livello del PRD per la riga di FR-054 (§ *Prove della matrice* del piano).
  public static func prdLevel(row: Int) -> String {
    switch row {
    case 1...5: supported
    case 9, 10: bestEffort
    default: unsupported
    }
  }

  /// Il rango di un livello: 2 per `supportato`, 1 per `best-effort`, 0 per gli altri.
  public static func rank(_ level: String) -> Int {
    switch level {
    case supported: 2
    case bestEffort: 1
    default: 0
    }
  }

  /// Il livello peggiore fra `levels` (la riga con due varianti prende il peggiore); `nil` se vuoto.
  public static func worst(_ levels: [String]) -> String? {
    levels.min { rank($0) < rank($1) }
  }
}
