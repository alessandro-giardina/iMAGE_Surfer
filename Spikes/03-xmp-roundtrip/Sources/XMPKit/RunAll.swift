import Foundation

// La composizione delle esecuzioni del banco: `xmpbench run-all` e i due parziali `roundtrip` e
// `interference`, sul modello di `Spikes/02-fsevents-identity/Sources/ProbeKit/RunAll.swift`,
// ripreso e non importato.
//
// Ogni esecuzione verifica prima le fixture e fallisce se divergono dal manifest, genera un
// `measurementId`, lavora in `<dati>/lavoro/<measurementId>/` e scrive un JSON in `runs/`:
// `<measurementId>.json` per `run-all`, `<measurementId>-<tipo>.json` per un parziale. Nessuna
// esecuzione scrive in `measurements/`: la copia della misura di riferimento è manuale.

/// Il JSON parziale di `xmpbench roundtrip` o `xmpbench interference`: le stesse sezioni di
/// `XMPMeasurement`, senza la decisione su ADR-013, che si calcola solo sulla misura completa.
public struct XMPPartialRun: Codable, Sendable, Equatable {
  /// `roundtrip` oppure `interference`.
  public var kind: String
  public var measurementId: String
  public var host: HostFingerprint
  /// SHA-256 di `fixtures/MANIFEST.json`.
  public var fixturesManifestDigest: String
  /// Ripetizioni di ciascuna prova (`roundtrip`) o di ciascuna cella (`interference`).
  public var repetitions: Int
  /// Riscritture consecutive del rating di R06: solo `roundtrip`.
  public var unknownFieldTrials: Int?
  /// Attesa dopo `PRONTO` dell'intruso coordinato a P2 e P3: solo `interference`.
  public var graceMs: Int?
  /// ISO 8601 UTC, al secondo.
  public var startedAt: String
  public var durationSeconds: Double
  public var roundtrip: [RoundtripTrial]
  public var unknownFields: [UnknownFieldResult]
  public var malformed: [MalformedResult]
  public var interference: [InterferenceCell]

  public init(
    kind: String, measurementId: String, host: HostFingerprint, fixturesManifestDigest: String,
    repetitions: Int, unknownFieldTrials: Int? = nil, graceMs: Int? = nil, startedAt: String,
    durationSeconds: Double, roundtrip: [RoundtripTrial] = [],
    unknownFields: [UnknownFieldResult] = [], malformed: [MalformedResult] = [],
    interference: [InterferenceCell] = []
  ) {
    self.kind = kind
    self.measurementId = measurementId
    self.host = host
    self.fixturesManifestDigest = fixturesManifestDigest
    self.repetitions = repetitions
    self.unknownFieldTrials = unknownFieldTrials
    self.graceMs = graceMs
    self.startedAt = startedAt
    self.durationSeconds = durationSeconds
    self.roundtrip = roundtrip
    self.unknownFields = unknownFields
    self.malformed = malformed
    self.interference = interference
  }
}

/// Le esecuzioni del banco.
public enum RunAll {
  /// Tipo del parziale di `xmpbench roundtrip`.
  public static let roundtripKind = "roundtrip"
  /// Tipo del parziale di `xmpbench interference`.
  public static let interferenceKind = "interference"

  /// Una sessione di misura: fixture verificate, `measurementId`, istante d'inizio e area di
  /// lavoro.
  struct Session {
    let measurementId: String
    let started: Date
    let fixturesManifestDigest: String
    let workRoot: URL

    /// Verifica le fixture e prepara l'area di lavoro `<dati>/lavoro/<measurementId>/`.
    ///
    /// - Throws: `FixtureError` se le fixture divergono dal manifest.
    init() throws {
      try verifyFixtures(at: XMPPaths.fixtures)
      started = Date()
      measurementId = makeMeasurementId(date: started)
      fixturesManifestDigest = try Fixtures.manifestDigest()
      workRoot = XMPPaths.dataDirectory.appending(
        path: "lavoro/\(measurementId)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: workRoot, withIntermediateDirectories: true)
    }

    var startedAt: String { MeasurementWriter.timestamp(started) }
    var duration: Double { Date().timeIntervalSince(started) }

    /// Rimuove l'area di lavoro, salvo `keep`.
    func finish(keep: Bool) {
      if !keep { try? FileManager.default.removeItem(at: workRoot) }
    }
  }

  /// `xmpbench run-all`: le prove da `R01` a `R07`, i campi sconosciuti e le 32 celle, nell'ordine
  /// modalità, punto, strategia, contenuto; poi la decisione di `Adr013Rule`, il JSON
  /// `runs/<measurementId>.json` e le righe `ESITO ADR-013 <esito>`, `MOTIVO <motivo>` per
  /// motivo e `MISURA <percorso>`.
  ///
  /// - Parameters:
  ///   - repetitions: ripetizioni di ogni cella delle intrusioni.
  ///   - unknownTrials: riscritture consecutive del rating di R06.
  ///   - graceMs: attesa dopo `PRONTO` dell'intruso coordinato a P2 e P3.
  ///   - roundtripRepetitions: ripetizioni di ciascuna prova salvo R06.
  ///   - keepWork: conserva l'area di lavoro invece di rimuoverla.
  /// - Returns: la misura e il percorso del JSON scritto.
  /// - Throws: `FixtureError` se le fixture divergono; un errore del banco.
  @discardableResult
  public static func run(
    repetitions: Int, unknownTrials: Int, graceMs: Int,
    roundtripRepetitions: Int = RoundtripTrials.defaultRepetitions, keepWork: Bool = false,
    print: (String) -> Void = { Swift.print($0) }
  ) throws -> (measurement: XMPMeasurement, url: URL) {
    let session = try Session()
    defer { session.finish(keep: keepWork) }
    let (trials, fields, malformed) = try RoundtripTrials.run(
      repetitions: roundtripRepetitions, unknownTrials: unknownTrials,
      workRoot: session.workRoot, print: print)
    let cells = try InterferenceTrials.run(
      modes: WriterMode.allCases, points: WritePoint.allCases,
      strategies: ReplaceStrategy.allCases, contents: WriterContent.allCases,
      repetitions: repetitions, graceMs: graceMs, workRoot: session.workRoot, print: print)
    var measurement = XMPMeasurement(
      measurementId: session.measurementId, host: HostFingerprint.current(),
      fixturesManifestDigest: session.fixturesManifestDigest, repetitions: repetitions,
      unknownFieldTrials: unknownTrials, graceMs: graceMs, startedAt: session.startedAt,
      durationSeconds: 0, roundtrip: trials, unknownFields: fields, malformed: [malformed],
      interference: cells, decision: Adr013Decision(outcome: "", reasons: []))
    measurement.decision = Adr013Rule.decide(measurement)
    measurement.durationSeconds = session.duration
    let url = XMPPaths.runs.appending(
      path: "\(session.measurementId).json", directoryHint: .notDirectory)
    try MeasurementWriter.write(measurement, to: url)
    print(TerminalLine.decision(measurement.decision))
    for reason in measurement.decision.reasons { print(TerminalLine.reason(reason)) }
    print("MISURA \(url.fileSystemPath)")
    return (measurement, url)
  }

  /// `xmpbench roundtrip`: le prove da `R01` a `R07` e i campi sconosciuti, in un parziale
  /// `runs/<measurementId>-roundtrip.json`, poi la riga `MISURA-PARZIALE <percorso>`.
  @discardableResult
  public static func roundtrip(
    repetitions: Int, unknownTrials: Int, print: (String) -> Void = { Swift.print($0) }
  ) throws -> (partial: XMPPartialRun, url: URL) {
    let session = try Session()
    defer { session.finish(keep: false) }
    let (trials, fields, malformed) = try RoundtripTrials.run(
      repetitions: repetitions, unknownTrials: unknownTrials, workRoot: session.workRoot,
      print: print)
    let partial = XMPPartialRun(
      kind: roundtripKind, measurementId: session.measurementId, host: HostFingerprint.current(),
      fixturesManifestDigest: session.fixturesManifestDigest, repetitions: repetitions,
      unknownFieldTrials: unknownTrials, startedAt: session.startedAt,
      durationSeconds: session.duration, roundtrip: trials, unknownFields: fields,
      malformed: [malformed])
    return (partial, try writePartial(partial, print: print))
  }

  /// `xmpbench interference`: le celle scelte dai filtri, in un parziale
  /// `runs/<measurementId>-interference.json`, poi la riga `MISURA-PARZIALE <percorso>`.
  @discardableResult
  public static func interference(
    modes: [WriterMode], points: [WritePoint], strategies: [ReplaceStrategy],
    contents: [WriterContent], repetitions: Int, graceMs: Int,
    print: (String) -> Void = { Swift.print($0) }
  ) throws -> (partial: XMPPartialRun, url: URL) {
    let session = try Session()
    defer { session.finish(keep: false) }
    let cells = try InterferenceTrials.run(
      modes: modes, points: points, strategies: strategies, contents: contents,
      repetitions: repetitions, graceMs: graceMs, workRoot: session.workRoot, print: print)
    let partial = XMPPartialRun(
      kind: interferenceKind, measurementId: session.measurementId,
      host: HostFingerprint.current(), fixturesManifestDigest: session.fixturesManifestDigest,
      repetitions: repetitions, graceMs: graceMs, startedAt: session.startedAt,
      durationSeconds: session.duration, interference: cells)
    return (partial, try writePartial(partial, print: print))
  }

  /// Scrive `runs/<measurementId>-<kind>.json` e stampa `MISURA-PARZIALE <percorso>`.
  static func writePartial(_ partial: XMPPartialRun, print: (String) -> Void) throws -> URL {
    let url = XMPPaths.runs.appending(
      path: "\(partial.measurementId)-\(partial.kind).json", directoryHint: .notDirectory)
    try MeasurementWriter.write(partial, to: url)
    print("MISURA-PARZIALE \(url.fileSystemPath)")
    return url
  }
}
