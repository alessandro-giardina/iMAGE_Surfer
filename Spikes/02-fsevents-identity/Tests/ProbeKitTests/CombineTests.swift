import Foundation
import Testing

@testable import ProbeKit

@Suite("Unione dei parziali nella misura")
struct CombineTests {
  static let host = HostFingerprint(
    model: "Mac15,3", osVersion: "Version 27.2 (Build 27C10)", osBuild: "27C10", uid: 501)

  static func partial(
    kind: String, volumeClass: String, testOnly: Bool = false,
    matrix: [MatrixTrial] = [], events: [EventTrial] = [], dataless: [DatalessTrial] = [],
    enumeration: [EnumerationCost] = []
  ) -> PartialRun {
    PartialRun(
      kind: kind, volumeClass: volumeClass, startedAt: "2026-11-29T10:00:00Z", host: host,
      fixturesDigest: String(repeating: "a", count: 64), testOnly: testOnly,
      volumes: [VolumeFacts(volumeClass: volumeClass, root: "/tmp/\(volumeClass)")],
      matrix: matrix, events: events, dataless: dataless, enumeration: enumeration)
  }

  static func delivered(_ trialId: String, _ volumeClass: String) -> EventTrial {
    EventTrial(
      volumeClass: volumeClass, trialId: trialId, manual: false,
      reps: (1...5).map { EventRep(rep: $0, delivered: true) })
  }

  static func eventsPartial(_ volumeClass: String) -> PartialRun {
    partial(
      kind: "events", volumeClass: volumeClass,
      events: [
        delivered("E01-local-write", volumeClass), delivered("E02-other-process", volumeClass),
        EventTrial(
          volumeClass: volumeClass, trialId: "E03-other-client", manual: false,
          notApplicableReason: "un solo Mac", reps: []),
        EventTrial(
          volumeClass: volumeClass, trialId: "E05-persisted-id", manual: false,
          reps: (1...5).map {
            EventRep(
              rep: $0, storeUUIDBefore: "U", storeUUIDAfter: "U", replayed: 3, expected: 3)
          }),
      ])
  }

  static func matrixPartial(_ volumeClass: String) -> PartialRun {
    partial(
      kind: "matrix", volumeClass: volumeClass,
      matrix: [
        SyntheticMatrix.trial(
          row: 4, id: "M04a-ext-safe-save-cocoa", volumeClass: volumeClass,
          (1...5).map { SyntheticMatrix.rep($0, [.documentId: .sopravvive]) }),
        SyntheticMatrix.trial(
          row: 4, id: "M04b-ext-safe-save-posix", volumeClass: volumeClass,
          (1...5).map { SyntheticMatrix.rep($0, sidecar: $0 < 5) }),
      ])
  }

  static func datalessPartial(_ volumeClass: String, o6Transferred: [Bool]) -> PartialRun {
    partial(
      kind: "dataless", volumeClass: volumeClass,
      dataless: [
        DatalessTrial(
          volumeClass: volumeClass, op: "O5-image-metadata", policy: .default,
          reps: [DatalessRep(rep: 1, file: "D13.jpg", sizeBytes: 1_000_000, transferred: true)]),
        DatalessTrial(
          volumeClass: volumeClass, op: "O6-read-content", policy: .default,
          reps: o6Transferred.enumerated().map {
            DatalessRep(
              rep: $0.offset + 1, file: "D1\($0.offset + 6).jpg", sizeBytes: 1_000_000,
              transferred: $0.element)
          }),
      ])
  }

  @Test("Due parziali si uniscono, con combinazione, livelli e meccanismo calcolati")
  func mergesTwoPartials() throws {
    let enumeration = EnumerationCost(
      volumeClass: "apfs-local", files: 1000, samplesMs: [10, 12], p50Ms: 10, p95Ms: 12)
    var events = Self.eventsPartial("apfs-local")
    events.enumeration = [enumeration]
    let measurement = try Combine.merge(
      partials: [("events.json", events), ("matrix.json", Self.matrixPartial("apfs-local"))],
      measurementId: "fsprobe-20261129T100000Z-0123abcd")

    #expect(measurement.measurementId == "fsprobe-20261129T100000Z-0123abcd")
    #expect(!measurement.testOnly)
    #expect(measurement.volumes.map(\.volumeClass) == ["apfs-local"])
    #expect(measurement.events.count == 4)
    #expect(measurement.matrix.count == 2)
    #expect(measurement.invalid.isEmpty)
    // M04a: sopravvive solo documentId; M04b: sidecar in 4 ripetizioni su 5.
    #expect(measurement.adoptedCombination == ["documentId"])
    #expect(
      measurement.matrixLevels.map(\.level) == [MatrixRule.supported, MatrixRule.bestEffort])
    #expect(
      measurement.mechanisms == [
        ClassMechanism(
          volumeClass: "apfs-local", mechanism: MechanismRule.notifications, limited: true,
          reasons: ["riga 4 scende a best-effort"])
      ])
  }

  @Test("Un parziale duplicato per tipo e classe è rifiutato, con i due nomi")
  func rejectsDuplicates() {
    let partials: [Combine.Source] = [
      ("a.json", Self.eventsPartial("apfs-local")),
      ("b.json", Self.eventsPartial("external-apfs")),
      ("c.json", Self.eventsPartial("apfs-local")),
    ]
    #expect(
      throws: CombineError.duplicate(
        kind: "events", volumeClass: "apfs-local", first: "a.json", second: "c.json")
    ) { try Combine.merge(partials: partials) }
    #expect(throws: CombineError.empty) { try Combine.merge(partials: []) }
  }

  @Test("O6 non trasferito in tutte le ripetizioni rende la misura non valida")
  func blindOracleInvalidates() throws {
    let blind = try Combine.merge(partials: [
      ("smb.json", Self.datalessPartial("network-smb", o6Transferred: [true, false, true])),
      ("drive.json", Self.datalessPartial("sync-gdrive", o6Transferred: [true, true, true])),
    ])
    #expect(blind.invalid == ["oracolo cieco: O6 su network-smb"])
    let smb = blind.mechanisms.first { $0.volumeClass == "network-smb" }
    #expect(smb?.reasons.contains("O5-image-metadata trasferisce") == true)

    let valid = try Combine.merge(partials: [
      ("smb.json", Self.datalessPartial("network-smb", o6Transferred: [true, true, true]))
    ])
    #expect(valid.invalid.isEmpty)
  }

  @Test("testOnly di un solo parziale si propaga alla misura")
  func testOnlyPropagates() throws {
    var flagged = Self.matrixPartial("external-exfat")
    flagged.testOnly = true
    let measurement = try Combine.merge(partials: [
      ("events.json", Self.eventsPartial("apfs-local")), ("matrix.json", flagged),
    ])
    #expect(measurement.testOnly)
    let clean = try Combine.merge(partials: [("events.json", Self.eventsPartial("apfs-local"))])
    #expect(!clean.testOnly)
  }

  @Test("La misura scritta si rilegge uguale")
  func roundTrip() throws {
    let measurement = try Combine.merge(partials: [
      ("events.json", Self.eventsPartial("apfs-local"))
    ])
    let decoded = try JSONDecoder().decode(
      ProbeKit.Measurement.self, from: MeasurementWriter.jsonData(measurement))
    #expect(decoded == measurement)
  }
}
