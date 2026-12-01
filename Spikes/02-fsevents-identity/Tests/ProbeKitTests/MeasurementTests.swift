import Foundation
import Testing

@testable import ProbeKit

@Suite("Schema della misura e righe a terminale")
struct MeasurementTests {
  private static let host = HostFingerprint(
    model: "Mac15,3", osVersion: "Version 27.2 (Build 27C10)", osBuild: "27C10", uid: 501)

  private static let volume = VolumeFacts(
    volumeClass: "external-exfat", root: "/Volumes/SPIKE02EXFAT/spike02",
    volumeUUID: "6A3D0D0E-6C1B-3C59-9A51-2C7A1E0F7B11", format: "exfat", isLocal: true,
    isInternal: false, physicalDisk: "disk4", busProtocol: "USB", virtualOrPhysical: "Physical",
    mediaName: "Flash Disk", solidState: true,
    fsEventsStoreUUID: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0", supportsPersistentIDs: false)

  /// Un parziale con un record per ciascun tipo di prova, e ogni campo facoltativo valorizzato.
  private static func fullPartial() -> PartialRun {
    PartialRun(
      kind: "identity", volumeClass: "external-exfat", startedAt: "2026-11-29T10:00:00Z",
      host: host, fixturesDigest: String(repeating: "a", count: 64), testOnly: true,
      volumes: [volume],
      identity: [
        IdentityCell(
          volumeClass: "external-exfat", primitive: .fileId, scenario: .rename,
          verdicts: [
            Verdict(
              rep: 1, outcome: .nonDisponibile, reason: "fileIdentifier nullo prima",
              outcomeImmediate: .nonDisponibile)
          ])
      ],
      matrix: [
        MatrixTrial(
          volumeClass: "external-exfat", row: 5, trialId: "M05-ext-copy-pair",
          reps: [
            MatrixRep(
              rep: 1, primitives: ["resourceId": .perso, "bookmark": .sopravvive],
              sidecarAccanto: true, distinctFromOriginal: true)
          ])
      ],
      events: [
        EventTrial(
          volumeClass: "external-exfat", trialId: "E05-persisted-id", manual: false,
          notApplicableReason: nil,
          reps: [
            EventRep(
              rep: 1, delivered: true, latencyMs: 12.5, flags: ["ItemCreated", "ItemIsFile"],
              parentFlags: ["Unmount"], streamSurvivesRemount: false, storeUUIDBefore: "U1",
              storeUUIDAfter: "U2", replayed: 3, expected: 3, note: "ciclo in mezzo")
          ]),
        EventTrial(
          volumeClass: "external-exfat", trialId: "E03-other-client", manual: false,
          notApplicableReason: "un solo Mac", reps: []),
      ],
      dataless: [
        DatalessTrial(
          volumeClass: "external-exfat", op: "O6-read-content", policy: .materializeOff,
          reps: [
            DatalessRep(
              rep: 1, file: "noise-0001.jpg", sizeBytes: 1_048_576, datalessBefore: true,
              datalessAfter: false, bytesDelta: 1_050_000, transferred: true,
              error: "EDEADLK")
          ])
      ],
      datalessSignals: [
        DatalessSignal(
          volumeClass: "external-exfat", signal: "SF_DATALESS", available: false, value: "0")
      ],
      enumeration: [
        EnumerationCost(
          volumeClass: "external-exfat", files: 1000, samplesMs: [10, 11, 12, 13, 14],
          p50Ms: 12, p95Ms: 14)
      ])
  }

  @Test("un PartialRun con un record per tipo fa andata e ritorno in JSON")
  func partialRoundTrip() throws {
    let partial = Self.fullPartial()
    let data = try MeasurementWriter.jsonData(partial)
    let decoded = try JSONDecoder().decode(PartialRun.self, from: data)
    #expect(decoded == partial)
    #expect(decoded.schemaVersion == 1)

    // I valori grezzi degli enum sono quelli che RESULT.md e i test di tracciabilità leggono.
    let text = String(decoding: data, as: UTF8.self)
    for raw in [
      "\"non-disponibile\"", "\"A1-rename\"", "\"fileId\"", "\"materialize-off\"",
      "\"sidecarAccanto\"",
    ] {
      #expect(text.contains(raw), "\(raw) assente dal JSON")
    }
  }

  @Test("una Measurement con i campi calcolati fa andata e ritorno in JSON")
  func measurementRoundTrip() throws {
    let partial = Self.fullPartial()
    let measurement = Measurement(
      measurementId: makeMeasurementId(), createdAt: "2026-11-29T11:00:00Z", host: Self.host,
      fixturesDigest: partial.fixturesDigest, testOnly: true, volumes: partial.volumes,
      identity: partial.identity, matrix: partial.matrix, events: partial.events,
      dataless: partial.dataless, datalessSignals: partial.datalessSignals,
      enumeration: partial.enumeration,
      matrixLevels: [
        MatrixLevel(
          row: 5, trialId: "M05-ext-copy-pair", volumeClass: "external-exfat",
          level: "supportato")
      ],
      adoptedCombination: ["bookmark", "volumeUuid"],
      mechanisms: [
        ClassMechanism(
          volumeClass: "external-exfat", mechanism: "notifiche+riconciliazione-periodica",
          limited: true, reasons: ["meccanismo diverso da notifiche"])
      ],
      invalid: ["sync-gdrive O6-read-content: controllo positivo cieco"])
    let data = try MeasurementWriter.jsonData(measurement)
    #expect(try JSONDecoder().decode(Measurement.self, from: data) == measurement)
  }

  @Test("writePartial scrive in runs/<tipo>-<classe>-<UTC>.json senza sovrascrivere")
  func writePartialNamesAndDoesNotOverwrite() throws {
    try withTemporaryDataDirectory { root in
      let date = Date(timeIntervalSince1970: 1_795_000_000)
      let stamp = MeasurementWriter.compactTimestamp(date)
      let partial = Self.fullPartial()

      let first = try MeasurementWriter.writePartial(partial, at: date)
      let second = try MeasurementWriter.writePartial(partial, at: date)

      #expect(
        first.deletingLastPathComponent().standardizedFileURL == ProbePaths.runs.standardizedFileURL
      )
      #expect(
        ProbePaths.runs.path(percentEncoded: false).hasPrefix(root.path(percentEncoded: false)))
      #expect(first.lastPathComponent == "identity-external-exfat-\(stamp).json")
      #expect(second.lastPathComponent == "identity-external-exfat-\(stamp)-2.json")
      #expect(try MeasurementWriter.load(PartialRun.self, from: first) == partial)
      #expect(stamp.wholeMatch(of: /[0-9]{8}T[0-9]{6}Z/) != nil)
    }
  }

  @Test("i percorsi dei dati e delle esecuzioni seguono FSBENCH_DATA_DIR e FSBENCH_RUNS_DIR")
  func pathsFollowEnvironment() throws {
    try withTemporaryDataDirectory { root in
      let rootPath = root.path(percentEncoded: false)
      #expect(ProbePaths.dataDirectory.path(percentEncoded: false).hasPrefix(rootPath))
      #expect(ProbePaths.runs.path(percentEncoded: false).hasPrefix(rootPath))
      #expect(ProbePaths.volumesConfig.lastPathComponent == "volumes.json")
      #expect(
        ProbePaths.volumesConfig.deletingLastPathComponent().standardizedFileURL
          == ProbePaths.dataDirectory.standardizedFileURL)
    }
  }

  @Test("measurementId ha la forma fsprobe-<UTC>-<8 esadecimali>")
  func measurementIdFormat() {
    let id = makeMeasurementId(date: Date(timeIntervalSince1970: 0))
    #expect(id.wholeMatch(of: /^fsprobe-\d{8}T\d{6}Z-[0-9a-f]{8}$/) != nil)
    #expect(id.hasPrefix("fsprobe-19700101T000000Z-"))
    #expect(isValidMeasurementId(id))
    #expect(!isValidMeasurementId("crash-matrix-19700101T000000Z-0123abcd"))
  }

  @Test("percentile nearest-rank")
  func percentileNearestRank() {
    let values = (1...20).map(Double.init)
    #expect(percentile(values, 95) == 19)
    #expect(percentile(values, 50) == 10)
    #expect(percentile(values, 100) == 20)
    #expect(percentile(values, 0) == 1)
    #expect(percentile(values.reversed(), 95) == 19)
    #expect(percentile([], 50) == nil)
  }

  @Test("la riga PROVA ha il formato fisso, con i campi nell'ordine dato")
  func provaLine() {
    let line = TerminalLine.prova(
      volumeClass: "external-exfat", trial: "A1-rename", rep: 3,
      fields: [
        ("resourceId", "perso"), ("fileId", "non-disponibile"), ("documentId", "non-disponibile"),
        ("volumeUuid", "sopravvive"), ("bookmark", "sopravvive"),
      ])
    #expect(
      line
        == "PROVA external-exfat A1-rename #3 resourceId=perso fileId=non-disponibile "
        + "documentId=non-disponibile volumeUuid=sopravvive bookmark=sopravvive")
    #expect(
      TerminalLine.prova(volumeClass: "apfs-local", trial: "E01-local-write", rep: 1, fields: [])
        == "PROVA apfs-local E01-local-write #1")
  }

  @Test("la riga VOLUME ha il formato di check-volumes")
  func volumeLine() {
    #expect(
      TerminalLine.volume(Self.volume, guard: "ok")
        == "VOLUME external-exfat presente uuid=6A3D0D0E-6C1B-3C59-9A51-2C7A1E0F7B11 "
        + "formato=exfat locale=sì interno=no fisico=Physical "
        + "archivioFSEvents=0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0 idPersistenti=no guardia=ok")
    let absent = VolumeFacts(volumeClass: "network-smb", root: "/tmp/mnt")
    #expect(
      TerminalLine.volume(absent, guard: "radice assente", present: false)
        == "VOLUME network-smb assente uuid=n/d formato=n/d locale=n/d interno=n/d fisico=n/d "
        + "archivioFSEvents=assente idPersistenti=n/d guardia=radice assente")
  }
}
