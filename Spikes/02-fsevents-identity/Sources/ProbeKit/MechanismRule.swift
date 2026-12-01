import Foundation

/// Le misure di una classe da cui `MechanismRule` decide il meccanismo di aggiornamento.
public struct MechanismStats: Sendable, Equatable {
  /// L'esito aggregato di una prova sugli eventi su una classe.
  public enum Tally: Sendable, Equatable {
    /// `passed` ripetizioni riuscite su `total`.
    case measured(passed: Int, total: Int)
    /// La prova ha un motivo di non applicabilità.
    case notApplicable
    /// La prova non è nella misura.
    case missing

    /// Vero solo per una prova misurata con tutte le ripetizioni riuscite.
    public var isFull: Bool {
      if case .measured(let passed, let total) = self { return total > 0 && passed == total }
      return false
    }
  }

  /// Una riga di FR-054 che il PRD dà `supportato` e che sulla classe scende a `level`.
  public struct RowDrop: Sendable, Equatable {
    public var row: Int
    public var level: String

    public init(row: Int, level: String) {
      self.row = row
      self.level = level
    }
  }

  public var volumeClass: String
  /// E01: ripetizioni con l'evento consegnato.
  public var e01: Tally
  /// E02: ripetizioni con l'evento consegnato.
  public var e02: Tally
  /// E03: ripetizioni con l'evento consegnato, oppure non applicabile.
  public var e03: Tally
  /// E05: ripetizioni in cui l'id persistito è applicabile.
  public var e05: Tally
  /// p95 dell'enumerazione di 1.000 file, in ms; `nil` se non misurato.
  public var enumerationP95Ms: Double?
  /// Le righe `supportato` del PRD scese di livello sulla classe.
  public var rowDrops: [RowDrop]
  /// Le operazioni di sola visualizzazione (O1–O5) che hanno provocato un trasferimento.
  public var transferringOps: [String]

  public init(
    volumeClass: String, e01: Tally, e02: Tally, e03: Tally, e05: Tally,
    enumerationP95Ms: Double?, rowDrops: [RowDrop] = [], transferringOps: [String] = []
  ) {
    self.volumeClass = volumeClass
    self.e01 = e01
    self.e02 = e02
    self.e03 = e03
    self.e05 = e05
    self.enumerationP95Ms = enumerationP95Ms
    self.rowDrops = rowDrops
    self.transferringOps = transferringOps
  }
}

/// Il meccanismo di aggiornamento di una classe e il suo supporto limitato: la regola dichiarata nel
/// piano prima della misura (§ *Costo di enumerazione e meccanismo di aggiornamento*). Funzione
/// pura.
public enum MechanismRule {
  public static let notifications = "notifiche"
  public static let notificationsAndReconciliation = "notifiche+riconciliazione-periodica"
  public static let periodicReconciliation = "riconciliazione-periodica"
  public static let manualRefresh = "aggiornamento-manuale"
  /// La soglia dell'enumerazione di 1.000 file: entro il 2% del periodo di 30 s.
  public static let enumerationThresholdMs = 600.0
  /// Il periodo dichiarato della riconciliazione.
  public static let reconciliationPeriodSeconds = 30.0

  /// Decide il meccanismo:
  ///
  /// | Meccanismo | Condizione |
  /// |---|---|
  /// | `notifiche` | E01 ed E02 al 100%; E03 al 100% o non applicabile; E05 applicabile |
  /// | `notifiche+riconciliazione-periodica` | E01 ed E02 al 100%, ma E03 sotto il 100% o E05 non applicabile; p95 ≤ 600 ms |
  /// | `riconciliazione-periodica` | E01 o E02 sotto il 100%; p95 ≤ 600 ms |
  /// | `aggiornamento-manuale` | ogni altro caso |
  ///
  /// Una prova assente dalla misura non vale mai «al 100%» né «applicabile», e un'enumerazione
  /// assente non rispetta la soglia: nessuna misura mancante favorisce un meccanismo.
  ///
  /// La classe è **limitata** se il meccanismo non è `notifiche`, se una riga `supportato` del PRD
  /// scende di livello, o se un'operazione O1–O5 trasferisce; le ragioni sono frasi fisse con la
  /// misura, tutte elencate: `E03 consegnato 0/5`, `E05 applicabile 2/5`,
  /// `enumerazione p95 812.3 ms > 600 ms`, `riga 4 scende a best-effort`,
  /// `O5-image-metadata trasferisce`.
  public static func decide(stats: MechanismStats) -> (
    mechanism: String, limited: Bool, reasons: [String]
  ) {
    let deliveryFull = stats.e01.isFull && stats.e02.isFull
    let e03OK = stats.e03.isFull || stats.e03 == .notApplicable
    let e05OK = stats.e05.isFull
    let enumerationOK = stats.enumerationP95Ms.map { $0 <= enumerationThresholdMs } ?? false

    let mechanism: String
    if deliveryFull && e03OK && e05OK {
      mechanism = notifications
    } else if deliveryFull && enumerationOK {
      mechanism = notificationsAndReconciliation
    } else if !deliveryFull && enumerationOK {
      mechanism = periodicReconciliation
    } else {
      mechanism = manualRefresh
    }

    var reasons: [String] = []
    if mechanism != notifications {
      if !stats.e01.isFull { reasons.append(describe("E01", stats.e01, verb: "consegnato")) }
      if !stats.e02.isFull { reasons.append(describe("E02", stats.e02, verb: "consegnato")) }
      if !e03OK { reasons.append(describe("E03", stats.e03, verb: "consegnato")) }
      if !e05OK { reasons.append(describe("E05", stats.e05, verb: "applicabile")) }
      if !enumerationOK {
        reasons.append(
          stats.enumerationP95Ms.map {
            "enumerazione p95 \(EventTrials.format($0)) ms > \(Int(enumerationThresholdMs)) ms"
          } ?? "enumerazione non misurata")
      }
    }
    for drop in stats.rowDrops.sorted(by: { $0.row < $1.row }) {
      reasons.append("riga \(drop.row) scende a \(drop.level)")
    }
    for op in stats.transferringOps.sorted() {
      reasons.append("\(op) trasferisce")
    }
    return (mechanism, !reasons.isEmpty, reasons)
  }

  /// `E01 consegnato 4/5`, `E05 non applicabile`, `E03 non misurato`.
  static func describe(_ trial: String, _ tally: MechanismStats.Tally, verb: String) -> String {
    switch tally {
    case .measured(let passed, let total): "\(trial) \(verb) \(passed)/\(total)"
    case .notApplicable: "\(trial) non applicabile"
    case .missing: "\(trial) non misurato"
    }
  }
}
