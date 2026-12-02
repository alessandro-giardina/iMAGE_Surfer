import Foundation

// La regola dell'esito su ADR-013 (AC-13), dichiarata nel piano di US-003 prima della misura e
// applicata qui alla lettera, come funzione pura della misura.
//
// Requisiti di base:
//
// - (a) tutte le prove `R01…R07` riuscite in ogni ripetizione;
// - (b) ogni campo sconosciuto sopravvissuto in tutte le prove (20 su 20 nella misura completa).
//
// Requisiti di protocollo per una strategia S:
//
// - (c) non coordinato, P1, P2 e P3, contenuti `conserva` e `cieco`: rilevata in ogni ripetizione
//   da un livello qualunque, e 0 `silentLoss`;
// - (d) coordinato, contenuto `conserva`, tutti i punti: 0 conflitti dichiarati, 0 valori persi, e
//   `coordinationWaitObserved` in ogni ripetizione a P2 e P3;
// - (e) P4 in entrambe le modalità e il coordinato `cieco`: `nextAccessDetected` in ogni
//   ripetizione in cui il sidecar finale differisce da quello scritto dal banco.
//
// Esiti, valutati in quest'ordine così che la regola sia totale:
//
// 1. `non-supportabile`: né `rename` né `swap` soddisfano (c) a P2 oppure a P3, cioè nessuna delle
//    due strategie soddisfa (c) a P2 e anche a P3. Un protocollo è una strategia sola: se una
//    copre P2 e l'altra P3, nessun protocollo copre entrambe le finestre;
// 2. `confermato`: (a), (b), (c), (d) ed (e) soddisfatti con `rename`, il protocollo come è scritto;
// 3. `emendato`: ogni altro caso.
//
// I motivi iniziano con una frase che riassume l'esito; seguono, uno per requisito fallito, la
// prova, il campo o la cella con i conteggi, per entrambe le strategie.
//
// Lettura di «il sidecar finale differisce da quello scritto» in (e): l'unico altro scrittore è
// l'intruso, che scrive sempre il proprio marchio, quindi il sidecar finale differisce da quello del
// banco esattamente quando contiene il marchio (`finalHasWriterMark`). In quelle ripetizioni il
// requisito è soddisfatto se l'accesso successivo lo rileva (`nextAccessDetected == true`) oppure
// se la scrittura stessa ha già dichiarato il conflitto (`conflictDeclared`, e allora
// `nextAccessDetected` è assente).

/// La regola dell'esito su ADR-013.
public enum Adr013Rule {
  /// Esito: il protocollo come è scritto, con `rename`, soddisfa tutti i requisiti.
  public static let confirmed = "confermato"
  /// Esito: ADR-013 va emendato.
  public static let amended = "emendato"
  /// Esito: nessuna strategia copre le finestre P2 e P3 contro uno scrittore non coordinato.
  public static let unsupportable = "non-supportabile"

  /// La modalità coordinata, come scritta nelle celle.
  static let coordinated = WriterMode.coordinata.rawValue
  /// La modalità non coordinata, come scritta nelle celle.
  static let uncoordinated = WriterMode.nonCoordinata.rawValue

  /// L'esito su ADR-013 della misura `m`, con i motivi. Funzione pura: nessun accesso al file
  /// system, al tempo o all'ambiente.
  public static func decide(_ m: XMPMeasurement) -> Adr013Decision {
    let baseA = requirementA(m)
    let baseB = requirementB(m)
    var protocolFailures: [ReplaceStrategy: [String]] = [:]
    var failedLetters: [ReplaceStrategy: [String]] = [:]
    var coveredWindow: [ReplaceStrategy: [WritePoint: Bool]] = [:]
    for strategy in ReplaceStrategy.allCases {
      let c = requirementC(m, strategy)
      let d = requirementD(m, strategy)
      let e = requirementE(m, strategy)
      protocolFailures[strategy] = c.failures + d + e
      coveredWindow[strategy] = c.satisfiedAt
      var letters: [String] = []
      if !baseA.isEmpty { letters.append("(a)") }
      if !baseB.isEmpty { letters.append("(b)") }
      if !c.failures.isEmpty { letters.append("(c)") }
      if !d.isEmpty { letters.append("(d)") }
      if !e.isEmpty { letters.append("(e)") }
      failedLetters[strategy] = letters
    }
    let failures =
      baseA + baseB + ReplaceStrategy.allCases.flatMap { protocolFailures[$0] ?? [] }

    let window: [WritePoint] = [.betweenCheckAndReplace, .betweenReplaceAndVerify]
    let covering = ReplaceStrategy.allCases.filter { strategy in
      window.allSatisfy { coveredWindow[strategy]?[$0] == true }
    }

    if covering.isEmpty {
      let detail = ReplaceStrategy.allCases.map { strategy in
        let uncovered = window.filter { coveredWindow[strategy]?[$0] != true }
        return "\(strategy.rawValue) fallisce a "
          + uncovered.map(\.rawValue).joined(separator: " e a ")
      }
      return Adr013Decision(
        outcome: unsupportable,
        reasons: [
          "non supportabile: nessuna strategia di sostituzione soddisfa (c) sia a P2 sia a P3 ("
            + detail.joined(separator: "; ") + ")"
        ] + failures)
    }

    let renameLetters = failedLetters[.rename] ?? []
    if renameLetters.isEmpty {
      return Adr013Decision(
        outcome: confirmed,
        reasons: ["confermato: rename soddisfa (a), (b), (c), (d) ed (e)"] + failures)
    }

    let summary = ReplaceStrategy.allCases.map { strategy in
      let letters = failedLetters[strategy] ?? []
      return letters.isEmpty
        ? "\(strategy.rawValue) soddisfa (a), (b), (c), (d) ed (e)"
        : "con \(strategy.rawValue) falliscono " + letters.joined(separator: ", ")
    }
    return Adr013Decision(
      outcome: amended,
      reasons: ["emendato: " + summary.joined(separator: "; ")] + failures)
  }

  // MARK: Requisiti di base

  /// (a) Ogni prova di `RoundtripTrials.catalog` presente e riuscita in ogni ripetizione.
  static func requirementA(_ m: XMPMeasurement) -> [String] {
    RoundtripTrials.catalog.compactMap { entry in
      guard let trial = m.roundtrip.first(where: { $0.id == entry.id }), !trial.reps.isEmpty
      else {
        return "(a) \(entry.id): assente dalla misura"
      }
      let passed = trial.reps.filter(\.ok).count
      guard passed != trial.reps.count else { return nil }
      return "(a) \(entry.id): riuscita \(passed)/\(trial.reps.count)"
    }
  }

  /// (b) Ogni campo sconosciuto sopravvissuto in tutte le `unknownFieldTrials` prove.
  static func requirementB(_ m: XMPMeasurement) -> [String] {
    guard !m.unknownFields.isEmpty else { return ["(b) nessun campo sconosciuto misurato"] }
    return m.unknownFields.compactMap { field in
      if field.trials == m.unknownFieldTrials, field.trials > 0, field.survived == field.trials {
        return nil
      }
      var reason = "(b) \(field.field): invariato \(field.survived)/\(field.trials)"
      if field.trials != m.unknownFieldTrials {
        reason += " su \(m.unknownFieldTrials) prove previste"
      }
      return reason
    }
  }

  // MARK: Requisiti di protocollo

  /// (c) per `strategy`: i fallimenti e, per P1, P2 e P3, se il requisito è soddisfatto in quel
  /// punto con entrambi i contenuti.
  static func requirementC(
    _ m: XMPMeasurement, _ strategy: ReplaceStrategy
  ) -> (failures: [String], satisfiedAt: [WritePoint: Bool]) {
    var failures: [String] = []
    var satisfiedAt: [WritePoint: Bool] = [:]
    for point in [WritePoint.beforeCheck, .betweenCheckAndReplace, .betweenReplaceAndVerify] {
      var satisfied = true
      for content in WriterContent.allCases {
        let id = cellId(uncoordinated, point, strategy, content)
        switch reps(m, uncoordinated, point, strategy, content) {
        case .failure(let missing):
          failures.append("(c) \(strategy.rawValue) \(id): \(missing.text)")
          satisfied = false
        case .success(let reps):
          let detected = reps.filter { $0.detection != "non-rilevata" }.count
          let silent = reps.filter(\.silentLoss).count
          guard detected != reps.count || silent > 0 else { continue }
          var reason = "(c) \(strategy.rawValue) \(id): rilevata \(detected)/\(reps.count)"
          if silent > 0 { reason += ", perdite silenziose \(silent)/\(reps.count)" }
          failures.append(reason)
          satisfied = false
        }
      }
      satisfiedAt[point] = satisfied
    }
    return (failures, satisfiedAt)
  }

  /// (d) per `strategy`: coordinato, `conserva`, P1…P4.
  static func requirementD(_ m: XMPMeasurement, _ strategy: ReplaceStrategy) -> [String] {
    WritePoint.allCases.compactMap { point in
      let id = cellId(coordinated, point, strategy, .conserva)
      switch reps(m, coordinated, point, strategy, .conserva) {
      case .failure(let missing):
        return "(d) \(strategy.rawValue) \(id): \(missing.text)"
      case .success(let reps):
        let n = reps.count
        let conflicts = reps.filter(\.conflictDeclared).count
        let lost = reps.filter { !$0.finalHasBenchValue || !$0.finalHasWriterMark }.count
        var parts: [String] = []
        if conflicts > 0 { parts.append("conflitti dichiarati \(conflicts)/\(n)") }
        if lost > 0 { parts.append("valori persi \(lost)/\(n)") }
        if point == .betweenCheckAndReplace || point == .betweenReplaceAndVerify {
          let waited = reps.filter { $0.coordinationWaitObserved == true }.count
          if waited != n { parts.append("attesa del coordinamento osservata \(waited)/\(n)") }
        }
        guard !parts.isEmpty else { return nil }
        return "(d) \(strategy.rawValue) \(id): " + parts.joined(separator: ", ")
      }
    }
  }

  /// (e) per `strategy`: P4 in entrambe le modalità ed entrambi i contenuti, e il coordinato
  /// `cieco` a ogni punto.
  static func requirementE(_ m: XMPMeasurement, _ strategy: ReplaceStrategy) -> [String] {
    var cells: [(mode: String, point: WritePoint, content: WriterContent)] = []
    for mode in [coordinated, uncoordinated] {
      for content in WriterContent.allCases {
        cells.append((mode, .afterVerify, content))
      }
    }
    for point in WritePoint.allCases where point != .afterVerify {
      cells.append((coordinated, point, .cieco))
    }
    return cells.compactMap { cell in
      let id = cellId(cell.mode, cell.point, strategy, cell.content)
      switch reps(m, cell.mode, cell.point, strategy, cell.content) {
      case .failure(let missing):
        return "(e) \(strategy.rawValue) \(id): \(missing.text)"
      case .success(let reps):
        let differing = reps.filter(\.finalHasWriterMark)
        let detected = differing.filter { $0.conflictDeclared || $0.nextAccessDetected == true }
        guard detected.count != differing.count else { return nil }
        return "(e) \(strategy.rawValue) \(id): accesso successivo rilevato "
          + "\(detected.count)/\(differing.count)"
      }
    }
  }

  // MARK: Celle

  /// Una cella mancante o incompleta.
  struct MissingCell: Error {
    let text: String
  }

  /// `<mode>/<point>/<strategy>/<content>`, come `InterferenceCell.id`.
  static func cellId(
    _ mode: String, _ point: WritePoint, _ strategy: ReplaceStrategy, _ content: WriterContent
  ) -> String {
    "\(mode)/\(point.rawValue)/\(strategy.rawValue)/\(content.rawValue)"
  }

  /// Le ripetizioni della cella, se c'è e ne ha `m.repetitions`.
  static func reps(
    _ m: XMPMeasurement, _ mode: String, _ point: WritePoint, _ strategy: ReplaceStrategy,
    _ content: WriterContent
  ) -> Result<[InterferenceRep], MissingCell> {
    guard
      let cell = m.interference.first(where: {
        $0.mode == mode && $0.point == point.rawValue && $0.strategy == strategy.rawValue
          && $0.content == content.rawValue
      })
    else {
      return .failure(MissingCell(text: "cella assente dalla misura"))
    }
    guard !cell.reps.isEmpty, cell.reps.count == m.repetitions else {
      return .failure(
        MissingCell(text: "ripetizioni \(cell.reps.count) su \(m.repetitions) previste"))
    }
    return .success(cell.reps)
  }
}
