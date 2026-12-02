import Foundation
import Testing

@testable import XMPKit

@Suite("Schema della misura")
struct MeasurementTests {
  private static let host = HostFingerprint(
    model: "Mac15,3", osVersion: "Version 27.2 (Build 27C10)", osBuild: "27C10", uid: 501)

  private static let writer = WriterReport(
    mode: "coordinata", content: "conserva", mark: "coordinata/P2/swap/conserva#1", pid: 4242,
    startedAt: 1_796_000_000.125, readyAt: 1_796_000_000.25, enteredAt: 1_796_000_001.5,
    wroteAt: 1_796_000_001.75, writtenSha256: String(repeating: "b", count: 64))

  /// Una misura sintetica con un record per ciascun tipo, e ogni campo facoltativo valorizzato.
  private static func fullMeasurement() -> XMPMeasurement {
    XMPMeasurement(
      measurementId: makeMeasurementId(), host: host,
      fixturesManifestDigest: String(repeating: "a", count: 64), repetitions: 20,
      unknownFieldTrials: 20, graceMs: 200, startedAt: "2026-12-02T10:00:00Z",
      durationSeconds: 123.5,
      roundtrip: [
        RoundtripTrial(
          id: "R04-etichetta-di-terzi", criterion: "AC-6",
          reps: [
            RoundtripRep(
              rep: 1, ok: true,
              checks: [
                Check(name: "label-dopo-scarto", expected: "Reject", observed: "Reject", ok: true)
              ],
              pids: [101, 102])
          ])
      ],
      unknownFields: [UnknownFieldResult(field: "altro:Valore@2", trials: 20, survived: 20)],
      malformed: [
        MalformedResult(
          file: "rotto.jpg.xmp", reason: "Line 5: Couldn't find end of Start Tag",
          rewritten: false, unchanged: true, leftovers: [])
      ],
      interference: [
        InterferenceCell(
          mode: "coordinata", point: "P2", strategy: "swap", content: "conserva",
          reps: [
            InterferenceRep(
              rep: 1, outcome: "scritto", detection: "non-rilevata", writer: writer,
              benchEnteredAt: 1_796_000_000.5, benchReleasedAt: 1_796_000_001.25,
              coordinationWaitObserved: true, finalHasBenchValue: true, finalHasWriterMark: true,
              conflictDeclared: false, silentLoss: false, previousRecovered: "assente",
              writerVersionPreserved: true, nextAccessDetected: true)
          ])
      ],
      decision: Adr013Decision(outcome: "emendato", reasons: ["(c) rename non rileva P2"]))
  }

  @Test("un XMPMeasurement con un record per tipo fa andata e ritorno in JSON")
  func measurementRoundTrip() throws {
    let measurement = Self.fullMeasurement()
    let data = try MeasurementWriter.jsonData(measurement)
    #expect(data.last == UInt8(ascii: "\n"))
    let decoded = try JSONDecoder().decode(XMPMeasurement.self, from: data)
    #expect(decoded == measurement)
    #expect(decoded.interference.first?.id == "coordinata/P2/swap/conserva")
  }

  @Test("write scrive su disco, load rilegge la stessa misura, e una misura non si sovrascrive")
  func writeAndLoad() throws {
    try withTemporaryDataDirectory { _ in
      let measurement = Self.fullMeasurement()
      let url = XMPPaths.runs.appending(
        path: "\(measurement.measurementId).json", directoryHint: .notDirectory)
      try MeasurementWriter.write(measurement, to: url)
      #expect(try MeasurementWriter.load(XMPMeasurement.self, from: url) == measurement)
      #expect(throws: (any Error).self) { try MeasurementWriter.write(measurement, to: url) }
    }
  }

  @Test("i campi facoltativi assenti restano assenti nel JSON e si rileggono come nil")
  func optionalFieldsRoundTrip() throws {
    var writer = Self.writer
    writer.mode = "non-coordinata"
    writer.enteredAt = nil
    let rep = InterferenceRep(
      rep: 2, outcome: "interferenza-alla-sostituzione", detection: "alla-sostituzione",
      writer: writer, benchEnteredAt: 1, benchReleasedAt: 2, finalHasBenchValue: true,
      finalHasWriterMark: false, conflictDeclared: true, silentLoss: false,
      previousRecovered: "recuperata")
    let data = try MeasurementWriter.jsonData(rep)
    let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(object["coordinationWaitObserved"] == nil)
    #expect(object["nextAccessDetected"] == nil)
    #expect((object["writer"] as? [String: Any])?["enteredAt"] == nil)
    #expect(try JSONDecoder().decode(InterferenceRep.self, from: data) == rep)
  }

  @Test("i nomi dei campi del JSON sono quelli dello schema dichiarato nel piano")
  func fieldNamesAreStable() throws {
    let measurement = Self.fullMeasurement()
    let object = try #require(
      try JSONSerialization.jsonObject(with: MeasurementWriter.jsonData(measurement))
        as? [String: Any])
    #expect(
      Set(object.keys) == [
        "measurementId", "host", "fixturesManifestDigest", "repetitions", "unknownFieldTrials",
        "graceMs", "startedAt", "durationSeconds", "roundtrip", "unknownFields", "malformed",
        "interference", "decision",
      ])

    let trial = try #require((object["roundtrip"] as? [[String: Any]])?.first)
    #expect(Set(trial.keys) == ["id", "criterion", "reps"])
    let roundtripRep = try #require((trial["reps"] as? [[String: Any]])?.first)
    #expect(Set(roundtripRep.keys) == ["rep", "ok", "checks", "pids"])
    let check = try #require((roundtripRep["checks"] as? [[String: Any]])?.first)
    #expect(Set(check.keys) == ["name", "expected", "observed", "ok"])

    let field = try #require((object["unknownFields"] as? [[String: Any]])?.first)
    #expect(Set(field.keys) == ["field", "trials", "survived"])
    let malformed = try #require((object["malformed"] as? [[String: Any]])?.first)
    #expect(Set(malformed.keys) == ["file", "reason", "rewritten", "unchanged", "leftovers"])

    let cell = try #require((object["interference"] as? [[String: Any]])?.first)
    #expect(Set(cell.keys) == ["mode", "point", "strategy", "content", "reps"])
    let rep = try #require((cell["reps"] as? [[String: Any]])?.first)
    #expect(
      Set(rep.keys) == [
        "rep", "outcome", "detection", "writer", "benchEnteredAt", "benchReleasedAt",
        "coordinationWaitObserved", "finalHasBenchValue", "finalHasWriterMark",
        "conflictDeclared", "silentLoss", "previousRecovered", "writerVersionPreserved",
        "nextAccessDetected",
      ])
    let writer = try #require(rep["writer"] as? [String: Any])
    #expect(
      Set(writer.keys) == [
        "mode", "content", "mark", "pid", "startedAt", "readyAt", "enteredAt", "wroteAt",
        "writtenSha256",
      ])

    let decision = try #require(object["decision"] as? [String: Any])
    #expect(Set(decision.keys) == ["outcome", "reasons"])
  }

  @Test("la riga JSON dello scrittore simulato si decodifica come WriterReport")
  func writerLineDecodes() throws {
    let line = """
      {"mode":"non-coordinata","content":"cieco","mark":"non-coordinata/P3/rename/cieco#7",\
      "pid":77,"startedAt":10.5,"readyAt":10.75,"wroteAt":11,"writtenSha256":"\
      \(String(repeating: "c", count: 64))"}
      """
    let report = try JSONDecoder().decode(WriterReport.self, from: Data(line.utf8))
    #expect(report.enteredAt == nil)
    #expect(report.pid == 77)
    #expect(report.wroteAt == 11)
  }

  @Test("measurementId ha la forma xmp-roundtrip-<UTC>-<8 esadecimali>")
  func measurementIdFormat() throws {
    let date = try #require(ISO8601DateFormatter().date(from: "2026-12-02T09:05:07Z"))
    let id = makeMeasurementId(date: date)
    #expect(id.hasPrefix("xmp-roundtrip-20261202T090507Z-"))
    #expect(isValidMeasurementId(id))
    #expect(isValidMeasurementId(makeMeasurementId()))
    #expect(makeMeasurementId(date: date) != id)
    #expect(!isValidMeasurementId("fsprobe-20261202T090507Z-0123abcd"))
    #expect(!isValidMeasurementId("xmp-roundtrip-20261202T090507Z-0123ABCD"))
    #expect(!isValidMeasurementId("xmp-roundtrip-20261202T090507Z-0123abc"))
    #expect(MeasurementWriter.timestamp(date) == "2026-12-02T09:05:07Z")
  }
}
