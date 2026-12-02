import Foundation
import Testing

@testable import XMPKit

/// La forma esatta delle righe di terminale di § *Misura e uscita a terminale*.
@Suite("Righe di terminale")
struct TerminalLineTests {
  private static let writer = WriterReport(
    mode: "non-coordinata", content: "conserva",
    mark: "non-coordinata/P2-fra-controllo-e-sostituzione/rename/conserva#3", pid: 4242,
    startedAt: 1, readyAt: 2, wroteAt: 3, writtenSha256: String(repeating: "b", count: 64))

  private static let cell = InterferenceCell(
    mode: "non-coordinata", point: "P2-fra-controllo-e-sostituzione", strategy: "rename",
    content: "conserva", reps: [])

  @Test("PROVA riuscita: id, ripetizione, esito e un oracolo nome=osservato per controllo")
  func trialLine() {
    let rep = RoundtripRep(
      rep: 2, ok: true,
      checks: [
        Check(name: "foto.jpg.xmp", expected: "presente", observed: "presente", ok: true),
        Check(name: "rilettura-rating", expected: "3", observed: "3", ok: true),
      ])
    #expect(
      TerminalLine.trial(id: "R01-nome", rep: rep)
        == "PROVA R01-nome #2 esito=ok foto.jpg.xmp=presente rilettura-rating=3")
  }

  @Test("PROVA fallita: l'oracolo fallito mostra osservato≠atteso; i pid in coda")
  func failedTrialLine() {
    let rep = RoundtripRep(
      rep: 1, ok: false,
      checks: [
        Check(name: "dopo-rimozione-label", expected: "Red", observed: "assente", ok: false),
        Check(name: "pid-diversi", expected: "si", observed: "si", ok: true),
      ],
      pids: [101, 102])
    #expect(
      TerminalLine.trial(id: "R04-etichetta-di-terzi", rep: rep)
        == "PROVA R04-etichetta-di-terzi #1 esito=fallita dopo-rimozione-label=assente≠Red "
        + "pid-diversi=si pid=101,102")
  }

  @Test("PROVA: un valore vuoto o con spazi va fra virgolette")
  func quotedOracle() {
    let rep = RoundtripRep(
      rep: 1, ok: false,
      checks: [Check(name: "label", expected: " Reject", observed: "", ok: false)])
    #expect(
      TerminalLine.trial(id: "R05-lettura-esterna", rep: rep)
        == "PROVA R05-lettura-esterna #1 esito=fallita label=\"\"≠\" Reject\"")
  }

  @Test("CAMPO: chiave, prove e invariato")
  func fieldLine() {
    #expect(
      TerminalLine.field(UnknownFieldResult(field: "altro:Valore@2", trials: 20, survived: 19))
        == "CAMPO altro:Valore@2 prove=20 invariato=19")
  }

  @Test("MALFORMATO: file, motivo fra virgolette su una riga, riscritto e invariato")
  func malformedLine() {
    let result = MalformedResult(
      file: "rotto.jpg.xmp", reason: "Line 5: Couldn't find \"end\"\n", rewritten: false,
      unchanged: true, leftovers: [])
    #expect(
      TerminalLine.malformed(result)
        == "MALFORMATO rotto.jpg.xmp motivo=\"Line 5: Couldn't find 'end'\" riscritto=no "
        + "invariato=si")
  }

  @Test("INTERFERENZA non rilevata: rilevata=no, perdita silenziosa, accesso successivo")
  func undetectedInterferenceLine() {
    let rep = InterferenceRep(
      rep: 3, outcome: "scritto", detection: "non-rilevata", writer: Self.writer,
      benchEnteredAt: 1.5, benchReleasedAt: 2.5, finalHasBenchValue: true,
      finalHasWriterMark: false, conflictDeclared: false, silentLoss: true,
      previousRecovered: "assente", nextAccessDetected: false)
    #expect(
      TerminalLine.interference(cell: Self.cell, rep: rep)
        == "INTERFERENZA non-coordinata P2-fra-controllo-e-sostituzione rename conserva #3 "
        + "esito=scritto rilevata=no perdita-silenziosa=si precedente=assente "
        + "accesso-successivo=no")
  }

  @Test("INTERFERENZA rilevata: il livello, e accesso successivo non pertinente se assente")
  func detectedInterferenceLine() {
    var cell = Self.cell
    cell.strategy = "swap"
    let rep = InterferenceRep(
      rep: 1, outcome: "interferenza-alla-sostituzione", detection: "alla-sostituzione",
      writer: Self.writer, benchEnteredAt: 1.5, benchReleasedAt: 2.5, finalHasBenchValue: true,
      finalHasWriterMark: false, conflictDeclared: true, silentLoss: false,
      previousRecovered: "recuperata", writerVersionPreserved: true)
    #expect(
      TerminalLine.interference(cell: cell, rep: rep)
        == "INTERFERENZA non-coordinata P2-fra-controllo-e-sostituzione swap conserva #1 "
        + "esito=interferenza-alla-sostituzione rilevata=alla-sostituzione "
        + "perdita-silenziosa=no precedente=recuperata accesso-successivo=non-pertinente")
  }

  @Test("ESITO ADR-013 e MOTIVO")
  func decisionLines() {
    let decision = Adr013Decision(outcome: "emendato", reasons: ["(c) rename …: rilevata 0/20"])
    #expect(TerminalLine.decision(decision) == "ESITO ADR-013 emendato")
    #expect(TerminalLine.reason("a\nb") == "MOTIVO a b")
  }
}
