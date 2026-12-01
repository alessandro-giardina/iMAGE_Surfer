import Foundation

// Schema del JSON di misura del cancello n°2.
//
// Ogni sottocomando di prova scrive un `PartialRun` in `runs/<tipo>-<classe>-<UTC>.json`;
// `fsbench combine` li unisce in un'unica `Measurement`, l'unica che si copia in `measurements/`.
// Tutti i tipi sono `Codable`, `Sendable` ed `Equatable`, e i nomi dei campi sono quelli letti dai
// test di tracciabilità di `RESULT.md`: rinominarli rompe la misura versionata.

// MARK: - Volume

/// I fatti osservati su un volume di prova, così come la misura li registra.
public struct VolumeFacts: Codable, Sendable, Equatable {
  /// Il valore grezzo della classe di volume (es. `external-exfat`).
  public var volumeClass: String
  /// La radice delle prove della classe.
  public var root: String
  /// `volumeUUIDStringKey`.
  public var volumeUUID: String?
  /// `statfs.f_fstypename` (es. `apfs`, `exfat`, `smbfs`).
  public var format: String?
  /// `volumeIsLocalKey`.
  public var isLocal: Bool?
  /// `Internal` del **disco fisico** che ospita il volume, oppure `volumeIsInternalKey` quando il
  /// disco fisico non esiste (cartella interna, condivisione di rete).
  public var isInternal: Bool?
  /// Identificatore del **disco fisico** (es. `disk4`), raggiunto da `APFSPhysicalStores` per APFS
  /// e da `ParentWholeDisk` per ExFAT.
  public var physicalDisk: String?
  /// `BusProtocol` del disco fisico (es. `USB`, `Disk Image`).
  public var busProtocol: String?
  /// `VirtualOrPhysical` del disco fisico.
  public var virtualOrPhysical: String?
  /// `MediaName` del disco fisico.
  public var mediaName: String?
  /// `SolidState` del disco fisico.
  public var solidState: Bool?
  /// `FSEventsCopyUUIDForDevice`: `nil` se l'archivio FSEvents è assente.
  public var fsEventsStoreUUID: String?
  /// `volumeSupportsPersistentIDsKey`.
  public var supportsPersistentIDs: Bool?
  /// `SMB_VERSION` di `smbutil statshares -m`, solo per la classe di rete.
  public var smbVersion: String?

  public init(
    volumeClass: String, root: String, volumeUUID: String? = nil, format: String? = nil,
    isLocal: Bool? = nil, isInternal: Bool? = nil, physicalDisk: String? = nil,
    busProtocol: String? = nil, virtualOrPhysical: String? = nil, mediaName: String? = nil,
    solidState: Bool? = nil, fsEventsStoreUUID: String? = nil,
    supportsPersistentIDs: Bool? = nil, smbVersion: String? = nil
  ) {
    self.volumeClass = volumeClass
    self.root = root
    self.volumeUUID = volumeUUID
    self.format = format
    self.isLocal = isLocal
    self.isInternal = isInternal
    self.physicalDisk = physicalDisk
    self.busProtocol = busProtocol
    self.virtualOrPhysical = virtualOrPhysical
    self.mediaName = mediaName
    self.solidState = solidState
    self.fsEventsStoreUUID = fsEventsStoreUUID
    self.supportsPersistentIDs = supportsPersistentIDs
    self.smbVersion = smbVersion
  }
}

// MARK: - Esiti e identità (AC-2)

/// Esito di una primitiva di identità in uno scenario.
public enum Outcome: String, Codable, Sendable, Equatable, CaseIterable {
  case sopravvive
  case perso
  /// La primitiva era già nulla prima dello scenario: non si sostituisce con un'altra (AC-7).
  case nonDisponibile = "non-disponibile"
  /// Lo scenario non si può eseguire sulla classe.
  case nonApplicabile = "non-applicabile"
}

/// Le cinque primitive di identità provate.
public enum Primitive: String, Codable, Sendable, Equatable, CaseIterable {
  /// `fileResourceIdentifierKey`.
  case resourceId
  /// `fileIdentifierKey` (inode).
  case fileId
  /// `documentIdentifierKey`, dopo `chflags(UF_TRACKED)`.
  case documentId
  /// `volumeUUIDStringKey`.
  case volumeUuid
  /// Bookmark persistente.
  case bookmark
}

/// Gli scenari delle primitive di identità.
public enum Scenario: String, Codable, Sendable, Equatable, CaseIterable {
  case rename = "A1-rename"
  case moveSameVolume = "A2-move-same-volume"
  case moveCrossVolume = "A3-move-cross-volume"
  case unmountRemount = "A4-unmount-remount"
  case unplug = "A5-unplug"
}

/// Verdetto di una ripetizione di una cella d'identità.
public struct Verdict: Codable, Sendable, Equatable {
  /// Numero della ripetizione, da 1.
  public var rep: Int
  public var outcome: Outcome
  /// Motivo dell'esito, obbligatorio per `non-disponibile` e `non-applicabile`.
  public var reason: String?
  /// Per `sync-gdrive`: l'esito del campione letto subito, prima dei 15 s di assestamento.
  public var outcomeImmediate: Outcome?

  public init(rep: Int, outcome: Outcome, reason: String? = nil, outcomeImmediate: Outcome? = nil) {
    self.rep = rep
    self.outcome = outcome
    self.reason = reason
    self.outcomeImmediate = outcomeImmediate
  }
}

/// Una cella (classe × primitiva × scenario) con le sue ripetizioni.
public struct IdentityCell: Codable, Sendable, Equatable {
  public var volumeClass: String
  public var primitive: Primitive
  public var scenario: Scenario
  public var verdicts: [Verdict]

  public init(volumeClass: String, primitive: Primitive, scenario: Scenario, verdicts: [Verdict]) {
    self.volumeClass = volumeClass
    self.primitive = primitive
    self.scenario = scenario
    self.verdicts = verdicts
  }
}

// MARK: - Matrice di FR-054 (AC-6)

/// Una ripetizione di una prova della matrice.
public struct MatrixRep: Codable, Sendable, Equatable {
  public var rep: Int
  /// Esito per primitiva, con chiave `Primitive.rawValue`.
  public var primitives: [String: Outcome]
  /// Vero se `<radice-nuova>.xmp` esiste accanto all'immagine dopo l'operazione.
  public var sidecarAccanto: Bool
  /// Solo per M05: vero se la copia ha identificatori distinti dall'originale.
  public var distinctFromOriginal: Bool?
  /// Motivo di ogni esito diverso da `sopravvive`, con chiave `Primitive.rawValue` (AC-7: anche
  /// `non-disponibile` e `non-applicabile` portano il motivo). Assente nei JSON che non lo hanno.
  public var reasons: [String: String]?

  public init(
    rep: Int, primitives: [String: Outcome], sidecarAccanto: Bool,
    distinctFromOriginal: Bool? = nil, reasons: [String: String]? = nil
  ) {
    self.rep = rep
    self.primitives = primitives
    self.sidecarAccanto = sidecarAccanto
    self.distinctFromOriginal = distinctFromOriginal
    self.reasons = reasons
  }
}

/// Una prova della matrice su una classe (es. `M04a-ext-safe-save-cocoa` della riga 4).
public struct MatrixTrial: Codable, Sendable, Equatable {
  public var volumeClass: String
  /// Riga di FR-054, da 1 a 10.
  public var row: Int
  public var trialId: String
  public var reps: [MatrixRep]

  public init(volumeClass: String, row: Int, trialId: String, reps: [MatrixRep]) {
    self.volumeClass = volumeClass
    self.row = row
    self.trialId = trialId
    self.reps = reps
  }
}

// MARK: - Eventi (AC-3)

/// Una ripetizione di una prova sugli eventi.
public struct EventRep: Codable, Sendable, Equatable {
  public var rep: Int
  /// Consegna dell'evento atteso; una scadenza è `false`, non un errore.
  public var delivered: Bool?
  /// Latenza fra la fine dell'operazione e il primo evento corrispondente.
  public var latencyMs: Double?
  /// Flag decodificati per nome sul flusso della radice.
  public var flags: [String]
  /// Flag decodificati sul flusso del genitore del punto di montaggio.
  public var parentFlags: [String]
  /// Se il flusso già aperto consegna ancora un evento dopo il rimontaggio.
  public var streamSurvivesRemount: Bool?
  public var storeUUIDBefore: String?
  public var storeUUIDAfter: String?
  /// Modifiche riprodotte prima di `HistoryDone`.
  public var replayed: Int?
  /// Modifiche attese nella riproduzione.
  public var expected: Int?
  public var note: String?
  /// Solo per le prove di smontaggio (`E04-unmount-remount`): i flag per flusso e per fase, con
  /// le chiavi di `EventRep.Phase`. `flags` e `parentFlags` ne sono l'unione. Assente nei JSON che
  /// non lo hanno.
  public var phaseFlags: [String: [String]]?

  /// Le chiavi di `phaseFlags`.
  public enum Phase: String, Sendable, CaseIterable {
    /// Flusso della radice, dall'avvio del flusso all'istante che precede il rimontaggio: in E04
    /// automatico comprende la guardia di `MountControl.cycle` prima dello smontaggio.
    case rootUnmount = "radice-smontaggio"
    /// Flusso della radice, dall'istante che precede il rimontaggio alla fine dell'osservazione:
    /// in E04 automatico comprende la guardia riverificata dopo il rimontaggio.
    case rootRemount = "radice-rimontaggio"
    /// Flusso del genitore del punto di montaggio, con i limiti di `rootUnmount`.
    case parentUnmount = "genitore-smontaggio"
    /// Flusso del genitore del punto di montaggio, con i limiti di `rootRemount`.
    case parentRemount = "genitore-rimontaggio"
  }

  public init(
    rep: Int, delivered: Bool? = nil, latencyMs: Double? = nil, flags: [String] = [],
    parentFlags: [String] = [], streamSurvivesRemount: Bool? = nil,
    storeUUIDBefore: String? = nil, storeUUIDAfter: String? = nil, replayed: Int? = nil,
    expected: Int? = nil, note: String? = nil, phaseFlags: [String: [String]]? = nil
  ) {
    self.rep = rep
    self.delivered = delivered
    self.latencyMs = latencyMs
    self.flags = flags
    self.parentFlags = parentFlags
    self.streamSurvivesRemount = streamSurvivesRemount
    self.storeUUIDBefore = storeUUIDBefore
    self.storeUUIDAfter = storeUUIDAfter
    self.replayed = replayed
    self.expected = expected
    self.note = note
    self.phaseFlags = phaseFlags
  }
}

/// Una prova sugli eventi su una classe (es. `E05-persisted-id`).
public struct EventTrial: Codable, Sendable, Equatable {
  public var volumeClass: String
  public var trialId: String
  /// Vero per le prove eseguite a mano dal revisore.
  public var manual: Bool
  /// Motivo della non applicabilità; con un motivo, `reps` è vuoto.
  public var notApplicableReason: String?
  public var reps: [EventRep]

  public init(
    volumeClass: String, trialId: String, manual: Bool, notApplicableReason: String? = nil,
    reps: [EventRep]
  ) {
    self.volumeClass = volumeClass
    self.trialId = trialId
    self.manual = manual
    self.notApplicableReason = notApplicableReason
    self.reps = reps
  }
}

// MARK: - File non materializzati e trasferimenti (AC-5)

/// Politica di materializzazione del thread che esegue l'operazione.
public enum DatalessPolicy: String, Codable, Sendable, Equatable, CaseIterable {
  case `default`
  /// `setiopolicy_np` con `IOPOL_MATERIALIZE_DATALESS_FILES_OFF`.
  case materializeOff = "materialize-off"
}

/// Una ripetizione di un'operazione su un file non materializzato.
public struct DatalessRep: Codable, Sendable, Equatable {
  public var rep: Int
  /// Nome del file usato.
  public var file: String
  /// Dimensione logica del file.
  public var sizeBytes: Int64
  /// `SF_DATALESS` prima dell'operazione.
  public var datalessBefore: Bool?
  /// `SF_DATALESS` dopo l'operazione.
  public var datalessAfter: Bool?
  /// Per SMB: byte in ingresso su `lo0` durante l'operazione, al netto del rumore.
  public var bytesDelta: Int64?
  public var transferred: Bool?
  /// Errore dell'operazione, atteso con `materialize-off` se l'operazione richiede il contenuto.
  public var error: String?

  public init(
    rep: Int, file: String, sizeBytes: Int64, datalessBefore: Bool? = nil,
    datalessAfter: Bool? = nil, bytesDelta: Int64? = nil, transferred: Bool? = nil,
    error: String? = nil
  ) {
    self.rep = rep
    self.file = file
    self.sizeBytes = sizeBytes
    self.datalessBefore = datalessBefore
    self.datalessAfter = datalessAfter
    self.bytesDelta = bytesDelta
    self.transferred = transferred
    self.error = error
  }
}

/// Un'operazione (`O0-idle` … `O6-read-content`) su una classe, con una politica.
public struct DatalessTrial: Codable, Sendable, Equatable {
  public var volumeClass: String
  public var op: String
  public var policy: DatalessPolicy
  public var reps: [DatalessRep]
  /// Solo per `sync-gdrive`: come `dataless prepare` ha liberato il contenuto dei file, `api`
  /// (`evictUbiquitousItem`) oppure `finder` («Rimuovi download»). Assente nei JSON che non lo
  /// hanno.
  public var evictionMethod: String?

  public init(
    volumeClass: String, op: String, policy: DatalessPolicy, reps: [DatalessRep],
    evictionMethod: String? = nil
  ) {
    self.volumeClass = volumeClass
    self.op = op
    self.policy = policy
    self.reps = reps
    self.evictionMethod = evictionMethod
  }
}

/// Un segnale che distingue un file non materializzato senza scaricarlo.
public struct DatalessSignal: Codable, Sendable, Equatable {
  public var volumeClass: String
  /// Nome del segnale (es. `SF_DATALESS`, `st_blocks`, `volumeIsLocal`).
  public var signal: String
  public var available: Bool
  /// Valore osservato, in forma testuale.
  public var value: String

  public init(volumeClass: String, signal: String, available: Bool, value: String) {
    self.volumeClass = volumeClass
    self.signal = signal
    self.available = available
    self.value = value
  }
}

// MARK: - Costo di enumerazione (AC-4)

/// Costo di enumerazione di `enum/` su una classe.
public struct EnumerationCost: Codable, Sendable, Equatable {
  public var volumeClass: String
  /// Numero di file enumerati.
  public var files: Int
  public var samplesMs: [Double]
  public var p50Ms: Double
  public var p95Ms: Double

  public init(volumeClass: String, files: Int, samplesMs: [Double], p50Ms: Double, p95Ms: Double) {
    self.volumeClass = volumeClass
    self.files = files
    self.samplesMs = samplesMs
    self.p50Ms = p50Ms
    self.p95Ms = p95Ms
  }
}

// MARK: - Campi calcolati della misura unica

/// Livello misurato di una prova della matrice su una classe.
public struct MatrixLevel: Codable, Sendable, Equatable {
  public var row: Int
  public var trialId: String
  public var volumeClass: String
  /// `supportato`, `best-effort` o `non supportato`.
  public var level: String

  public init(row: Int, trialId: String, volumeClass: String, level: String) {
    self.row = row
    self.trialId = trialId
    self.volumeClass = volumeClass
    self.level = level
  }
}

/// Meccanismo di aggiornamento deciso per una classe, e se il supporto è limitato.
public struct ClassMechanism: Codable, Sendable, Equatable {
  public var volumeClass: String
  public var mechanism: String
  public var limited: Bool
  /// Tutte le ragioni del supporto limitato; vuoto se non limitato.
  public var reasons: [String]

  public init(volumeClass: String, mechanism: String, limited: Bool, reasons: [String]) {
    self.volumeClass = volumeClass
    self.mechanism = mechanism
    self.limited = limited
    self.reasons = reasons
  }
}

// MARK: - JSON parziale e misura unica

/// Il JSON parziale scritto da un sottocomando di prova su una classe.
public struct PartialRun: Codable, Sendable, Equatable {
  /// Versione dello schema dei parziali.
  public static let currentSchemaVersion = 1

  public var schemaVersion: Int
  /// Tipo di prova (es. `identity`, `matrix`, `events`, `dataless`, `enumeration`): è il prefisso
  /// del nome del file.
  public var kind: String
  public var volumeClass: String
  /// ISO 8601 UTC, al secondo.
  public var startedAt: String
  public var host: HostFingerprint
  /// SHA-256 di `fixtures/MANIFEST.json`.
  public var fixturesDigest: String
  /// Vero se una guardia ha accettato un volume solo per l'eccezione dei test.
  public var testOnly: Bool
  public var volumes: [VolumeFacts]
  public var identity: [IdentityCell]
  public var matrix: [MatrixTrial]
  public var events: [EventTrial]
  public var dataless: [DatalessTrial]
  public var datalessSignals: [DatalessSignal]
  public var enumeration: [EnumerationCost]

  public init(
    schemaVersion: Int = PartialRun.currentSchemaVersion, kind: String, volumeClass: String,
    startedAt: String, host: HostFingerprint, fixturesDigest: String, testOnly: Bool,
    volumes: [VolumeFacts], identity: [IdentityCell] = [], matrix: [MatrixTrial] = [],
    events: [EventTrial] = [], dataless: [DatalessTrial] = [],
    datalessSignals: [DatalessSignal] = [], enumeration: [EnumerationCost] = []
  ) {
    self.schemaVersion = schemaVersion
    self.kind = kind
    self.volumeClass = volumeClass
    self.startedAt = startedAt
    self.host = host
    self.fixturesDigest = fixturesDigest
    self.testOnly = testOnly
    self.volumes = volumes
    self.identity = identity
    self.matrix = matrix
    self.events = events
    self.dataless = dataless
    self.datalessSignals = datalessSignals
    self.enumeration = enumeration
  }
}

/// La misura unica, prodotta da `fsbench combine`: l'unica che si versiona in `measurements/`.
public struct Measurement: Codable, Sendable, Equatable {
  /// `fsprobe-<UTC yyyyMMdd'T'HHmmss'Z'>-<8 esadecimali>`.
  public var measurementId: String
  /// ISO 8601 UTC, al secondo.
  public var createdAt: String
  public var host: HostFingerprint
  public var fixturesDigest: String
  /// Una misura `testOnly` non si può versionare.
  public var testOnly: Bool
  public var volumes: [VolumeFacts]
  public var identity: [IdentityCell]
  public var matrix: [MatrixTrial]
  public var events: [EventTrial]
  public var dataless: [DatalessTrial]
  public var datalessSignals: [DatalessSignal]
  public var enumeration: [EnumerationCost]
  /// Livello misurato di ogni prova della matrice su ogni classe.
  public var matrixLevels: [MatrixLevel]
  /// La combinazione di primitive adottata per ADR-011, come `Primitive.rawValue`.
  public var adoptedCombination: [String]
  public var mechanisms: [ClassMechanism]
  /// Prove o classi la cui misura non vale (es. un controllo positivo cieco), con il motivo.
  public var invalid: [String]

  public init(
    measurementId: String, createdAt: String, host: HostFingerprint, fixturesDigest: String,
    testOnly: Bool, volumes: [VolumeFacts], identity: [IdentityCell] = [],
    matrix: [MatrixTrial] = [], events: [EventTrial] = [], dataless: [DatalessTrial] = [],
    datalessSignals: [DatalessSignal] = [], enumeration: [EnumerationCost] = [],
    matrixLevels: [MatrixLevel] = [], adoptedCombination: [String] = [],
    mechanisms: [ClassMechanism] = [], invalid: [String] = []
  ) {
    self.measurementId = measurementId
    self.createdAt = createdAt
    self.host = host
    self.fixturesDigest = fixturesDigest
    self.testOnly = testOnly
    self.volumes = volumes
    self.identity = identity
    self.matrix = matrix
    self.events = events
    self.dataless = dataless
    self.datalessSignals = datalessSignals
    self.enumeration = enumeration
    self.matrixLevels = matrixLevels
    self.adoptedCombination = adoptedCombination
    self.mechanisms = mechanisms
    self.invalid = invalid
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

  /// Scrive `partial` in `runs/<kind>-<classe>-<yyyyMMdd'T'HHmmss'Z'>.json`, creando la directory.
  ///
  /// Due parziali dello stesso tipo e classe nello stesso secondo non si sovrascrivono: il secondo
  /// riceve il suffisso `-2`, il terzo `-3`, e così via.
  ///
  /// - Returns: il file scritto.
  @discardableResult
  public static func writePartial(_ partial: PartialRun, at date: Date = Date()) throws -> URL {
    let directory = ProbePaths.runs
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let base = "\(partial.kind)-\(partial.volumeClass)-\(compactTimestamp(date))"
    var destination = directory.appending(path: "\(base).json", directoryHint: .notDirectory)
    var suffix = 2
    while FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
      destination = directory.appending(
        path: "\(base)-\(suffix).json", directoryHint: .notDirectory)
      suffix += 1
    }
    try jsonData(partial).write(to: destination, options: .withoutOverwriting)
    return destination
  }

  /// Istante in ISO 8601 UTC, al secondo: `startedAt` e `createdAt`.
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

/// Un nuovo `measurementId` per l'istante dato: `fsprobe-<yyyyMMdd'T'HHmmss'Z'>-<8 esadecimali>`.
public func makeMeasurementId(date: Date = Date()) -> String {
  let suffix = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(8)
  return "fsprobe-\(MeasurementWriter.compactTimestamp(date))-\(suffix)"
}

/// Vero se `id` ha la forma di un `measurementId`.
public func isValidMeasurementId(_ id: String) -> Bool {
  id.wholeMatch(of: /fsprobe-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{8}/) != nil
}

/// Percentile `p` (da 0 a 100) di `values` con il metodo nearest-rank: il valore di rango
/// `⌈p·n/100⌉` dei valori ordinati, almeno il primo. `nil` se `values` è vuoto.
public func percentile(_ values: [Double], _ p: Double) -> Double? {
  guard !values.isEmpty else { return nil }
  let sorted = values.sorted()
  let rank = Int((p * Double(sorted.count) / 100).rounded(.up))
  return sorted[min(max(rank, 1), sorted.count) - 1]
}
