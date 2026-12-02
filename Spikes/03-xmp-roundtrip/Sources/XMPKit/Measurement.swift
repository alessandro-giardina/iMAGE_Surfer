import Foundation

// Schema del JSON di misura del cancello n°3.
//
// `xmpbench run-all` scrive un `XMPMeasurement` in `runs/<measurementId>.json`; la misura di
// riferimento si copia a mano in `measurements/`, ed è l'unica versionata. Tutti i tipi sono
// `Codable`, `Sendable` ed `Equatable`, e i nomi dei campi sono quelli letti dal protocollo di
// scrittura, dalle prove, da `RESULT.md` e dai suoi test di tracciabilità: rinominarli rompe la
// misura versionata.
//
// `MeasurementWriter`, `makeMeasurementId` e `isValidMeasurementId` sono copiati da
// `Spikes/02-fsevents-identity/Sources/ProbeKit/Measurement.swift`, non importati.

// MARK: - Prove di andata e ritorno (AC-3…AC-9)

/// Un oracolo di una ripetizione: che cosa si attendeva, che cosa si è osservato, ed è riuscito.
public struct Check: Codable, Sendable, Equatable {
  /// Nome dell'oracolo (es. `sidecar-esiste`).
  public var name: String
  public var expected: String
  public var observed: String
  public var ok: Bool

  public init(name: String, expected: String, observed: String, ok: Bool) {
    self.name = name
    self.expected = expected
    self.observed = observed
    self.ok = ok
  }
}

/// Una ripetizione di una prova di andata e ritorno.
public struct RoundtripRep: Codable, Sendable, Equatable {
  /// Numero della ripetizione, da 1.
  public var rep: Int
  /// Vero se ogni oracolo di `checks` è riuscito.
  public var ok: Bool
  public var checks: [Check]
  /// I pid dei processi figli usati dalla ripetizione (R04: due pid diversi), altrimenti vuoto.
  public var pids: [Int32]

  public init(rep: Int, ok: Bool, checks: [Check], pids: [Int32] = []) {
    self.rep = rep
    self.ok = ok
    self.checks = checks
    self.pids = pids
  }
}

/// Una prova di andata e ritorno con le sue ripetizioni.
public struct RoundtripTrial: Codable, Sendable, Equatable {
  /// Da `R01-nome` a `R07-malformato`.
  public var id: String
  /// Il criterio di accettazione provato (es. `AC-3`).
  public var criterion: String
  public var reps: [RoundtripRep]

  public init(id: String, criterion: String, reps: [RoundtripRep]) {
    self.id = id
    self.criterion = criterion
    self.reps = reps
  }
}

/// La sopravvivenza di un campo sconosciuto alle riscritture del rating (AC-8).
public struct UnknownFieldResult: Codable, Sendable, Equatable {
  /// La chiave dell'inventario (es. `dc:subject`, `altro:Valore@2`, `riempimento`).
  public var field: String
  /// Le riscritture provate.
  public var trials: Int
  /// Le riscritture dopo cui la forma canonica del campo coincide con l'originale.
  public var survived: Int

  public init(field: String, trials: Int, survived: Int) {
    self.field = field
    self.trials = trials
    self.survived = survived
  }
}

/// L'esito su un sidecar malformato (AC-9).
public struct MalformedResult: Codable, Sendable, Equatable {
  /// Il sidecar provato (es. `rotto.jpg.xmp`).
  public var file: String
  /// Il motivo riportato dal protocollo.
  public var reason: String
  /// Vero se il sidecar è stato riscritto: atteso `false`.
  public var rewritten: Bool
  /// Vero se il sidecar ha ancora lo SHA-256 del manifest: atteso `true`.
  public var unchanged: Bool
  /// I file temporanei o le copie rimasti nella cartella dell'immagine: atteso vuoto.
  public var leftovers: [String]

  public init(file: String, reason: String, rewritten: Bool, unchanged: Bool, leftovers: [String]) {
    self.file = file
    self.reason = reason
    self.rewritten = rewritten
    self.unchanged = unchanged
    self.leftovers = leftovers
  }
}

// MARK: - Intrusioni nella finestra di scrittura (AC-10, AC-11)

/// La riga JSON che `xmpwriter` stampa all'uscita. Gli istanti sono secondi dall'epoca, letti con
/// `Date()`.
public struct WriterReport: Codable, Sendable, Equatable {
  /// `coordinata` o `non-coordinata`.
  public var mode: String
  /// `conserva` o `cieco`.
  public var content: String
  /// Il valore di `simw:Mark` scritto (es. `coordinata/P2/rename/conserva#3`).
  public var mark: String
  public var pid: Int32
  public var startedAt: Double
  /// Subito prima di chiedere il coordinamento, o di scrivere: l'istante di `PRONTO`.
  public var readyAt: Double
  /// L'ingresso nel blocco coordinato: assente in modalità `non-coordinata`.
  public var enteredAt: Double?
  public var wroteAt: Double
  public var writtenSha256: String

  public init(
    mode: String, content: String, mark: String, pid: Int32, startedAt: Double, readyAt: Double,
    enteredAt: Double? = nil, wroteAt: Double, writtenSha256: String
  ) {
    self.mode = mode
    self.content = content
    self.mark = mark
    self.pid = pid
    self.startedAt = startedAt
    self.readyAt = readyAt
    self.enteredAt = enteredAt
    self.wroteAt = wroteAt
    self.writtenSha256 = writtenSha256
  }
}

/// Una ripetizione di una cella delle intrusioni.
public struct InterferenceRep: Codable, Sendable, Equatable {
  /// I valori ammessi di `detection`, colonne di AC-11.
  public static let detectionValues = [
    "al-controllo", "alla-sostituzione", "alla-verifica", "non-rilevata",
  ]
  /// I valori ammessi di `previousRecovered`.
  public static let previousRecoveredValues = ["recuperata", "non-recuperata", "assente"]

  /// Numero della ripetizione, da 1.
  public var rep: Int
  /// L'esito del protocollo del banco (es. `scritto`, `ribasato`, `conflitto-al-controllo`).
  public var outcome: String
  /// Il livello che ha rilevato l'intruso, uno di `detectionValues`.
  public var detection: String
  public var writer: WriterReport
  /// Ingresso del banco nel blocco coordinato, secondi dall'epoca.
  public var benchEnteredAt: Double
  /// Rilascio del blocco coordinato da parte del banco, secondi dall'epoca.
  public var benchReleasedAt: Double
  /// `enteredAt ≥ benchReleasedAt`: solo modalità coordinata, punti P2 e P3, altrimenti assente.
  public var coordinationWaitObserved: Bool?
  /// Il valore chiesto dal banco (rating 4) è nel sidecar finale.
  public var finalHasBenchValue: Bool
  /// Il marchio dell'intruso è nel sidecar finale.
  public var finalHasWriterMark: Bool
  /// Esito diverso da `scritto` e `ribasato`.
  public var conflictDeclared: Bool
  /// Un valore assente dal sidecar finale senza alcun conflitto dichiarato.
  public var silentLoss: Bool
  /// Uno di `previousRecoveredValues`: la copia della versione precedente, se esiste, recuperata
  /// con lo SHA-256 osservato al controllo.
  public var previousRecovered: String
  /// La versione dell'intruso è conservata (nel sidecar finale o fra gli intrusi), se pertinente.
  public var writerVersionPreserved: Bool?
  /// Un nuovo controllo della versione dopo l'uscita dell'intruso rileva che il sidecar non è più
  /// quello scritto dal banco, se pertinente.
  public var nextAccessDetected: Bool?

  public init(
    rep: Int, outcome: String, detection: String, writer: WriterReport, benchEnteredAt: Double,
    benchReleasedAt: Double, coordinationWaitObserved: Bool? = nil, finalHasBenchValue: Bool,
    finalHasWriterMark: Bool, conflictDeclared: Bool, silentLoss: Bool, previousRecovered: String,
    writerVersionPreserved: Bool? = nil, nextAccessDetected: Bool? = nil
  ) {
    self.rep = rep
    self.outcome = outcome
    self.detection = detection
    self.writer = writer
    self.benchEnteredAt = benchEnteredAt
    self.benchReleasedAt = benchReleasedAt
    self.coordinationWaitObserved = coordinationWaitObserved
    self.finalHasBenchValue = finalHasBenchValue
    self.finalHasWriterMark = finalHasWriterMark
    self.conflictDeclared = conflictDeclared
    self.silentLoss = silentLoss
    self.previousRecovered = previousRecovered
    self.writerVersionPreserved = writerVersionPreserved
    self.nextAccessDetected = nextAccessDetected
  }
}

/// Una cella delle intrusioni: modalità × punto × strategia × contenuto, con le sue ripetizioni.
public struct InterferenceCell: Codable, Sendable, Equatable {
  /// `coordinata` o `non-coordinata`.
  public var mode: String
  /// `P1`, `P2`, `P3` o `P4`.
  public var point: String
  /// `rename` o `swap`.
  public var strategy: String
  /// `conserva` o `cieco`.
  public var content: String
  public var reps: [InterferenceRep]

  /// `<mode>/<point>/<strategy>/<content>`. Calcolato, non scritto nel JSON.
  public var id: String { "\(mode)/\(point)/\(strategy)/\(content)" }

  public init(
    mode: String, point: String, strategy: String, content: String, reps: [InterferenceRep]
  ) {
    self.mode = mode
    self.point = point
    self.strategy = strategy
    self.content = content
    self.reps = reps
  }
}

// MARK: - Esito su ADR-013 (AC-13)

/// L'esito su ADR-013 calcolato dalla regola dichiarata prima della misura, con i motivi.
public struct Adr013Decision: Codable, Sendable, Equatable {
  /// I valori ammessi di `outcome`.
  public static let outcomeValues = ["confermato", "emendato", "non-supportabile"]

  /// Uno di `outcomeValues`.
  public var outcome: String
  public var reasons: [String]

  public init(outcome: String, reasons: [String]) {
    self.outcome = outcome
    self.reasons = reasons
  }
}

// MARK: - Misura

/// La misura completa di `xmpbench run-all`: l'unica che si versiona in `measurements/`.
public struct XMPMeasurement: Codable, Sendable, Equatable {
  /// `xmp-roundtrip-<UTC yyyyMMdd'T'HHmmss'Z'>-<8 esadecimali>`.
  public var measurementId: String
  public var host: HostFingerprint
  /// SHA-256 di `fixtures/MANIFEST.json`.
  public var fixturesManifestDigest: String
  /// Ripetizioni di ogni cella delle intrusioni.
  public var repetitions: Int
  /// Riscritture consecutive del rating di R06.
  public var unknownFieldTrials: Int
  /// Attesa dopo `PRONTO` dell'intruso coordinato a P2 e P3, in millisecondi.
  public var graceMs: Int
  /// ISO 8601 UTC, al secondo.
  public var startedAt: String
  public var durationSeconds: Double
  public var roundtrip: [RoundtripTrial]
  public var unknownFields: [UnknownFieldResult]
  public var malformed: [MalformedResult]
  public var interference: [InterferenceCell]
  public var decision: Adr013Decision

  public init(
    measurementId: String, host: HostFingerprint, fixturesManifestDigest: String,
    repetitions: Int, unknownFieldTrials: Int, graceMs: Int, startedAt: String,
    durationSeconds: Double, roundtrip: [RoundtripTrial], unknownFields: [UnknownFieldResult],
    malformed: [MalformedResult], interference: [InterferenceCell], decision: Adr013Decision
  ) {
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
    self.decision = decision
  }
}

// MARK: - Scrittura e lettura

/// Scrittura e lettura dei JSON del banco: chiavi ordinate, indentati, terminati da un a capo.
public enum MeasurementWriter {
  /// Il JSON di `value`, con chiavi ordinate e leggibile.
  public static func jsonData(_ value: some Encodable) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
    var data = try encoder.encode(value)
    data.append(Data("\n".utf8))
    return data
  }

  /// Rilegge un JSON scritto da `jsonData(_:)`.
  public static func load<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
    try JSONDecoder().decode(type, from: Data(contentsOf: url))
  }

  /// Scrive `value` in `url`, creando la directory che lo contiene. Un file già presente non si
  /// sovrascrive: una misura scritta non si cambia.
  public static func write(_ value: some Encodable, to url: URL) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try jsonData(value).write(to: url, options: .withoutOverwriting)
  }

  /// Istante in ISO 8601 UTC, al secondo: `startedAt`.
  public static func timestamp(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    formatter.timeZone = TimeZone(identifier: "UTC")
    return formatter.string(from: date)
  }

  /// Istante UTC compatto, `yyyyMMdd'T'HHmmss'Z'`, dei nomi dei file.
  public static func compactTimestamp(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
    return formatter.string(from: date)
  }
}

/// Un nuovo `measurementId` per l'istante dato: `xmp-roundtrip-<yyyyMMdd'T'HHmmss'Z'>-<8 hex>`.
public func makeMeasurementId(date: Date = Date()) -> String {
  let suffix = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(8)
  return "xmp-roundtrip-\(MeasurementWriter.compactTimestamp(date))-\(suffix)"
}

/// Vero se `id` ha la forma di un `measurementId`.
public func isValidMeasurementId(_ id: String) -> Bool {
  id.wholeMatch(of: /xmp-roundtrip-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{8}/) != nil
}
