import Foundation
import Testing

@testable import XMPKit

/// La regola dell'esito su ADR-013 (AC-13), su misure sintetiche costruite qui: nessun processo e
/// nessun file.
@Suite("Regola dell'esito su ADR-013")
struct Adr013RuleTests {
  private static let repetitions = 20
  private static let unknownTrials = 20

  private static let host = HostFingerprint(
    model: "Mac15,3", osVersion: "Version 27.2 (Build 27C10)", osBuild: "27C10", uid: 501)

  /// Una ripetizione ideale della cella: il non coordinato a P1…P3 è rilevato alla verifica con
  /// la versione precedente recuperata; ogni altra cella scrive senza conflitto, con il marchio
  /// dell'intruso nel sidecar finale rilevato all'accesso successivo; il coordinato a P2 e P3
  /// attende il rilascio.
  private static func idealRep(
    _ mode: WriterMode, _ point: WritePoint, _ content: WriterContent, _ n: Int
  ) -> InterferenceRep {
    let writer = WriterReport(
      mode: mode.rawValue, content: content.rawValue,
      mark: "\(mode.rawValue)/\(point.rawValue)#\(n)", pid: 1000 + Int32(n), startedAt: 10,
      readyAt: 10.1, enteredAt: mode == .coordinata ? 11 : nil, wroteAt: 11.1,
      writtenSha256: String(repeating: "c", count: 64))
    let window = point == .betweenCheckAndReplace || point == .betweenReplaceAndVerify
    if mode == .nonCoordinata, point != .afterVerify {
      return InterferenceRep(
        rep: n, outcome: "interferenza-alla-verifica", detection: "alla-verifica", writer: writer,
        benchEnteredAt: 10.5, benchReleasedAt: 10.9, finalHasBenchValue: true,
        finalHasWriterMark: true, conflictDeclared: true, silentLoss: false,
        previousRecovered: "recuperata")
    }
    return InterferenceRep(
      rep: n, outcome: "scritto", detection: "non-rilevata", writer: writer, benchEnteredAt: 10.5,
      benchReleasedAt: 10.9, coordinationWaitObserved: mode == .coordinata && window ? true : nil,
      finalHasBenchValue: content == .conserva, finalHasWriterMark: true, conflictDeclared: false,
      silentLoss: content == .cieco, previousRecovered: "assente", nextAccessDetected: true)
  }

  /// Una misura in cui `rename` e `swap` soddisfano ogni requisito: prove riuscite, 12 campi
  /// sopravvissuti 20 su 20, 32 celle ideali da 20 ripetizioni.
  private static func perfectMeasurement() -> XMPMeasurement {
    let trials = RoundtripTrials.catalog.map { entry in
      RoundtripTrial(
        id: entry.id, criterion: entry.criterion,
        reps: (1...5).map { n in
          RoundtripRep(
            rep: n, ok: true,
            checks: [
              Check(name: "esito-scrittura", expected: "scritto", observed: "scritto", ok: true)
            ])
        })
    }
    let fields = [
      "altro:Valore@2", "commento#1", "dc:subject", "dc:title", "dichiarazione-xml",
      "photoshop:DateCreated", "riempimento", "sconosciuto:Struttura", "x:xmptk",
      "xmp:CreatorTool", "xpacket-fine", "xpacket-inizio",
    ].map { UnknownFieldResult(field: $0, trials: unknownTrials, survived: unknownTrials) }
    var cells: [InterferenceCell] = []
    for mode in WriterMode.allCases {
      for point in WritePoint.allCases {
        for strategy in ReplaceStrategy.allCases {
          for content in WriterContent.allCases {
            cells.append(
              InterferenceCell(
                mode: mode.rawValue, point: point.rawValue, strategy: strategy.rawValue,
                content: content.rawValue,
                reps: (1...repetitions).map { idealRep(mode, point, content, $0) }))
          }
        }
      }
    }
    return XMPMeasurement(
      measurementId: "xmp-roundtrip-20261202T100000Z-0123abcd", host: host,
      fixturesManifestDigest: String(repeating: "a", count: 64), repetitions: repetitions,
      unknownFieldTrials: unknownTrials, graceMs: 200, startedAt: "2026-12-02T10:00:00Z",
      durationSeconds: 60, roundtrip: trials, unknownFields: fields,
      malformed: [
        MalformedResult(
          file: "rotto.jpg.xmp", reason: "Line 5", rewritten: false, unchanged: true,
          leftovers: [])
      ],
      interference: cells, decision: Adr013Decision(outcome: "", reasons: []))
  }

  /// Applica `change` alle ripetizioni `reps` (da 1) della cella non coordinata a `point` con
  /// `strategy` e `content`: l'intruso non è rilevato e il suo valore è perso in silenzio.
  private static func undetected(
    _ m: inout XMPMeasurement, point: WritePoint, strategy: ReplaceStrategy,
    content: WriterContent, reps: ClosedRange<Int>
  ) {
    let index = m.interference.firstIndex {
      $0.mode == WriterMode.nonCoordinata.rawValue && $0.point == point.rawValue
        && $0.strategy == strategy.rawValue && $0.content == content.rawValue
    }!
    for n in reps {
      m.interference[index].reps[n - 1].outcome = "scritto"
      m.interference[index].reps[n - 1].detection = "non-rilevata"
      m.interference[index].reps[n - 1].conflictDeclared = false
      m.interference[index].reps[n - 1].finalHasWriterMark = false
      m.interference[index].reps[n - 1].silentLoss = true
      m.interference[index].reps[n - 1].previousRecovered = "assente"
      m.interference[index].reps[n - 1].nextAccessDetected = false
    }
  }

  @Test("tutto pulito con rename: confermato")
  func perfectRenameIsConfirmed() {
    let decision = Adr013Rule.decide(Self.perfectMeasurement())
    #expect(decision.outcome == "confermato")
    #expect(decision.reasons.count == 1)
    #expect(decision.reasons.first?.hasPrefix("confermato: rename soddisfa") == true)
  }

  @Test("rename con P2 non rilevata 20/20 e swap perfetto: emendato, e il motivo nomina la cella")
  func renameMissingP2IsAmended() {
    var m = Self.perfectMeasurement()
    Self.undetected(
      &m, point: .betweenCheckAndReplace, strategy: .rename, content: .conserva, reps: 1...20)
    let decision = Adr013Rule.decide(m)
    #expect(decision.outcome == "emendato")
    #expect(
      decision.reasons.contains(
        "(c) rename non-coordinata/P2-fra-controllo-e-sostituzione/rename/conserva: "
          + "rilevata 0/20, perdite silenziose 20/20"))
    #expect(decision.reasons.first?.contains("swap soddisfa") == true)
    #expect(!decision.reasons.contains { $0.hasPrefix("(c) swap") })
  }

  @Test("entrambe le strategie con P3 non rilevata in una ripetizione: non-supportabile")
  func bothStrategiesMissingP3AreUnsupportable() {
    var m = Self.perfectMeasurement()
    for strategy in ReplaceStrategy.allCases {
      Self.undetected(
        &m, point: .betweenReplaceAndVerify, strategy: strategy, content: .conserva, reps: 7...7)
    }
    let decision = Adr013Rule.decide(m)
    #expect(decision.outcome == "non-supportabile")
    for strategy in ["rename", "swap"] {
      #expect(
        decision.reasons.contains(
          "(c) \(strategy) non-coordinata/P3-fra-sostituzione-e-verifica/\(strategy)/conserva: "
            + "rilevata 19/20, perdite silenziose 1/20"))
    }
  }

  @Test("rename scoperto a P2 e swap scoperto a P3: nessun protocollo copre la finestra")
  func splitCoverageIsUnsupportable() {
    var m = Self.perfectMeasurement()
    Self.undetected(
      &m, point: .betweenCheckAndReplace, strategy: .rename, content: .cieco, reps: 1...20)
    Self.undetected(
      &m, point: .betweenReplaceAndVerify, strategy: .swap, content: .cieco, reps: 3...3)
    #expect(Adr013Rule.decide(m).outcome == "non-supportabile")
  }

  @Test(
    "un campo sconosciuto 19/20 con il protocollo perfetto: emendato, e il motivo nomina il campo")
  func unknownFieldLossIsAmended() {
    var m = Self.perfectMeasurement()
    let index = m.unknownFields.firstIndex { $0.field == "dc:subject" }!
    m.unknownFields[index].survived = 19
    let decision = Adr013Rule.decide(m)
    #expect(decision.outcome == "emendato")
    #expect(decision.reasons.contains("(b) dc:subject: invariato 19/20"))
  }

  @Test("una prova R04 fallita: emendato")
  func failedTrialIsAmended() {
    var m = Self.perfectMeasurement()
    let index = m.roundtrip.firstIndex { $0.id == "R04-etichetta-di-terzi" }!
    m.roundtrip[index].reps[2].ok = false
    let decision = Adr013Rule.decide(m)
    #expect(decision.outcome == "emendato")
    #expect(decision.reasons.contains("(a) R04-etichetta-di-terzi: riuscita 4/5"))
  }

  @Test("un coordinato conserva che perde il marchio: emendato per (d)")
  func coordinatedLossIsAmended() {
    var m = Self.perfectMeasurement()
    let index = m.interference.firstIndex {
      $0.id == "coordinata/P2-fra-controllo-e-sostituzione/rename/conserva"
    }!
    m.interference[index].reps[0].finalHasWriterMark = false
    m.interference[index].reps[0].coordinationWaitObserved = false
    let decision = Adr013Rule.decide(m)
    #expect(decision.outcome == "emendato")
    #expect(
      decision.reasons.contains(
        "(d) rename coordinata/P2-fra-controllo-e-sostituzione/rename/conserva: "
          + "valori persi 1/20, attesa del coordinamento osservata 19/20"))
  }

  @Test("una cella mancante non conferma il protocollo")
  func missingCellIsNotConfirmed() {
    var m = Self.perfectMeasurement()
    m.interference.removeAll { $0.id == "coordinata/P4-dopo-la-verifica/rename/cieco" }
    let decision = Adr013Rule.decide(m)
    #expect(decision.outcome == "emendato")
    #expect(
      decision.reasons.contains(
        "(e) rename coordinata/P4-dopo-la-verifica/rename/cieco: cella assente dalla misura"))
  }

  @Test("la regola è pura: la stessa misura dà la stessa decisione")
  func ruleIsDeterministic() {
    var m = Self.perfectMeasurement()
    Self.undetected(
      &m, point: .betweenCheckAndReplace, strategy: .rename, content: .cieco, reps: 1...20)
    #expect(Adr013Rule.decide(m) == Adr013Rule.decide(m))
    #expect(Adr013Decision.outcomeValues.contains(Adr013Rule.decide(m).outcome))
  }
}
