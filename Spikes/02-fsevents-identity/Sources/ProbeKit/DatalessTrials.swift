import Darwin
import Foundation
import ImageIO

/// Le operazioni delle prove sui file non materializzati (AC-5), nell'ordine del piano.
public enum DatalessOp: String, Sendable, Equatable, CaseIterable {
  /// Controllo del rumore: nessuna operazione.
  case idle = "O0-idle"
  /// Enumeratore della sola cartella dell'operazione, con le chiavi del piano.
  case enumerate = "O1-enumerate"
  /// `lstat` più i metadati del file system.
  case stat = "O2-stat"
  /// `contentType` e `localizedTypeDescription`.
  case type = "O3-type"
  /// Creazione del bookmark.
  case bookmark = "O4-bookmark"
  /// `CGImageSourceCopyPropertiesAtIndex` con `kCGImageSourceShouldCache = false`.
  case imageMetadata = "O5-image-metadata"
  /// Lettura integrale: il **controllo positivo**, deve risultare trasferito.
  case readContent = "O6-read-content"

  /// Le operazioni che agiscono su file dedicati, da O1 a O6.
  public static let fileOperations: [DatalessOp] = allCases.filter { $0 != .idle }

  /// Vero per le operazioni di sola visualizzazione, da O1 a O5: se una trasferisce, la classe è
  /// limitata.
  public var isViewOnly: Bool { self != .idle && self != .readContent }
}

/// Lo stato di `dataless prepare`, salvato in `<dati>/dataless-<classe>.json` e riletto da
/// `dataless run`.
public struct DatalessPreparation: Codable, Sendable, Equatable {
  public var volumeClass: String
  /// ISO 8601 UTC, al secondo.
  public var preparedAt: String
  /// Solo per `sync-gdrive`: `api` oppure `finder`.
  public var evictionMethod: String?
  /// La dimensione di ogni file, con chiave il percorso relativo a `dataless/`.
  public var sizes: [String: Int64]

  public init(
    volumeClass: String, preparedAt: String, evictionMethod: String? = nil,
    sizes: [String: Int64]
  ) {
    self.volumeClass = volumeClass
    self.preparedAt = preparedAt
    self.evictionMethod = evictionMethod
    self.sizes = sizes
  }

  /// `<dati>/dataless-<classe>.json`.
  public static func url(for volumeClass: VolumeClass) -> URL {
    ProbePaths.dataDirectory.appending(
      path: "dataless-\(volumeClass.rawValue).json", directoryHint: .notDirectory)
  }
}

/// Errori delle prove sui file non materializzati.
public enum DatalessError: Error, Equatable, CustomStringConvertible, LocalizedError {
  /// La classe non ha file non materializzati: le celle sono `non-applicabile`.
  case notApplicable(VolumeClass)
  /// `dataless run` senza una preparazione valida: i file elencati mancano o non sono `dataless`.
  case preparationMissing([String])
  /// I file non sono diventati `dataless` entro l'attesa.
  case evictionTimeout([String])

  public var description: String {
    switch self {
    case .notApplicable(let volumeClass):
      "\(volumeClass.rawValue): file sempre locali, prove non applicabili "
        + "(solo sync-gdrive e network-smb)"
    case .preparationMissing(let files):
      "preparazione mancante su \(files.count) file: esegui fsbench dataless prepare"
    case .evictionTimeout(let files):
      "\(files.count) file non sono diventati dataless entro "
        + "\(Int(DatalessTrials.evictionTimeout)) s: \(files.joined(separator: ", "))"
    }
  }

  public var errorDescription: String? { description }
}

/// L'esito di `dataless run`: le prove e i segnali di distinguibilità.
public struct DatalessRunResult: Sendable, Equatable {
  public var trials: [DatalessTrial]
  public var signals: [DatalessSignal]

  public init(trials: [DatalessTrial], signals: [DatalessSignal]) {
    self.trials = trials
    self.signals = signals
  }
}

/// Le prove sui file non materializzati e sui trasferimenti (AC-5), per `sync-gdrive` e
/// `network-smb`.
///
/// I 24 file stanno in `dataless/<op>/D<nn>.jpg` (3 per operazione da O1 a O6, `D01`–`D18`) e in
/// `dataless/materialize-off/<op>/D<nn>.jpg` (1 per operazione, `D19`–`D24`).
///
/// Oracoli:
/// - **Drive**: `transferred = datalessBefore && !datalessAfter`, con `SF_DATALESS` letto da
///   `lstat`;
/// - **SMB**: il volume si rimonta prima di ogni operazione; `transferred` se il delta dei byte in
///   ingresso su `lo0`, al netto della mediana di `O0-idle`, è almeno il 50% della dimensione.
public enum DatalessTrials {
  /// File per operazione con la politica predefinita.
  public static let filesPerOperation = 3
  /// Lato e qualità dei JPEG di rumore, circa 1 MB ciascuno.
  public static let imageWidth = 1200
  public static let imageHeight = 900
  public static let jpegQuality = 0.9
  /// Ripetizioni di `O0-idle`.
  public static let idleRepetitions = 3
  /// Durata di `O0-idle`: nessuna operazione, per un tempo dell'ordine della lettura integrale.
  public static let idleDuration: TimeInterval = 1
  /// Frazione della dimensione del file oltre la quale il delta di `lo0` vale «trasferito».
  public static let transferFraction = 0.5
  /// Attesa massima del caricamento su Drive prima di chiedere conferma al revisore.
  public static let uploadTimeout: TimeInterval = 600
  /// Attesa massima dei file `dataless` dopo la liberazione del contenuto.
  public static let evictionTimeout: TimeInterval = 600
  /// Per Drive: pausa fra l'operazione e la rilettura di `SF_DATALESS`, perché un trasferimento
  /// avviato in modo asincrono dall'operazione si veda.
  public static let driveSettle: TimeInterval = 1
  /// Il nome della cartella delle prove, sotto la radice.
  public static let directoryName = "dataless"
  /// La sottocartella della variante con la materializzazione spenta.
  public static let materializeOffName = "materialize-off"

  /// Un file della preparazione.
  public struct Slot: Sendable, Equatable {
    public var op: DatalessOp
    public var policy: DatalessPolicy
    /// Il numero del file, da 1 a 24: anche il `seed` del JPEG.
    public var index: Int
    /// Il percorso relativo a `dataless/`.
    public var relativePath: String
  }

  /// I 24 file, nell'ordine di esecuzione.
  public static var slots: [Slot] {
    var result: [Slot] = []
    for (offset, op) in DatalessOp.fileOperations.enumerated() {
      for position in 1...filesPerOperation {
        let index = offset * filesPerOperation + position
        result.append(
          Slot(
            op: op, policy: .default, index: index,
            relativePath: "\(op.rawValue)/\(fileName(index))"))
      }
    }
    let base = DatalessOp.fileOperations.count * filesPerOperation
    for (offset, op) in DatalessOp.fileOperations.enumerated() {
      let index = base + offset + 1
      result.append(
        Slot(
          op: op, policy: .materializeOff, index: index,
          relativePath: "\(materializeOffName)/\(op.rawValue)/\(fileName(index))"))
    }
    return result
  }

  /// `D<nn>.jpg`.
  static func fileName(_ index: Int) -> String {
    "D" + (index < 10 ? "0\(index)" : "\(index)") + ".jpg"
  }

  // MARK: - Preparazione

  /// `dataless prepare`: scrive i 24 JPEG di rumore e salva `DatalessPreparation`.
  ///
  /// - **Drive**: in `<radice>/dataless/`; attende il caricamento (`ubiquitousItemIsUploadedKey`,
  ///   altrimenti chiede al revisore di confermarlo con Invio); chiama `evictUbiquitousItem` su ogni
  ///   file e, se lancia, stampa l'azione manuale in Finder; attende fino a 600 s che tutti siano
  ///   `dataless`. Registra il metodo, `api` oppure `finder`.
  /// - **SMB**: in `<cartella condivisa>/spike02/dataless/`, dal lato del server: il client non li
  ///   ha mai letti.
  ///
  /// - Throws: `DatalessError.notApplicable` per le altre classi; `TrialError` se la classe non è
  ///   configurata o la guardia rifiuta; `DatalessError.evictionTimeout`.
  @discardableResult
  public static func prepare(
    volumeClass: VolumeClass, config: VolumeConfig,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment,
    uploadTimeout: TimeInterval = uploadTimeout,
    evictionTimeout: TimeInterval = evictionTimeout,
    waitForEnter: () -> Void, print: (String) -> Void
  ) throws -> DatalessPreparation {
    guard volumeClass == .syncGDrive || volumeClass == .networkSMB else {
      throw DatalessError.notApplicable(volumeClass)
    }
    let classConfig = try TrialSupport.verifiedConfig(
      volumeClass, config: config, allowVirtual: allowVirtual)
    let writeRoot = try writingRoot(classConfig)
    let base = writeRoot.appending(path: directoryName, directoryHint: .isDirectory)
    try TrialSupport.remove([base], within: [writeRoot])

    var sizes: [String: Int64] = [:]
    var urls: [URL] = []
    for slot in slots {
      let url = base.appending(path: slot.relativePath, directoryHint: .notDirectory)
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      sizes[slot.relativePath] = try makeNoiseJPEG(
        at: url, width: imageWidth, height: imageHeight, quality: jpegQuality,
        seed: UInt64(slot.index))
      urls.append(url)
    }

    var method: String?
    if volumeClass == .syncGDrive {
      method = try evict(
        urls, uploadTimeout: uploadTimeout, evictionTimeout: evictionTimeout,
        waitForEnter: waitForEnter, print: print)
    }
    let preparation = DatalessPreparation(
      volumeClass: volumeClass.rawValue, preparedAt: MeasurementWriter.timestamp(Date()),
      evictionMethod: method, sizes: sizes)
    let destination = DatalessPreparation.url(for: volumeClass)
    try FileManager.default.createDirectory(
      at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    try MeasurementWriter.jsonData(preparation).write(to: destination, options: .atomic)
    print(
      "PREPARATO \(volumeClass.rawValue) file=\(slots.count) metodo=\(method ?? TerminalLine.missing)"
    )
    return preparation
  }

  /// Dove `prepare` scrive: la radice per Drive, `<cartella condivisa>/spike02` per SMB.
  static func writingRoot(_ config: ClassConfig) throws -> URL {
    guard config.volumeClass == .networkSMB else { return config.rootURL }
    guard let backing = config.backingDir else {
      throw TrialError.guardRefused(.networkSMB, "cartella condivisa non configurata")
    }
    return URL(filePath: backing, directoryHint: .isDirectory)
      .appending(path: VolumeClass.networkSMB.rootName, directoryHint: .isDirectory)
  }

  /// Attende il caricamento su Drive, libera il contenuto e attende che i file siano `dataless`.
  ///
  /// - Returns: `api` se `evictUbiquitousItem` è riuscita su ogni file, altrimenti `finder`.
  static func evict(
    _ urls: [URL], uploadTimeout: TimeInterval, evictionTimeout: TimeInterval,
    waitForEnter: () -> Void, print: (String) -> Void
  ) throws -> String {
    let root = VolumeClass.syncGDrive.rootName
    if waitForUploads(urls, timeout: uploadTimeout) != true {
      print(
        "AZIONE: attendi che \(root)/\(directoryName) risulti caricata su Google Drive, "
          + "poi premi Invio")
      waitForEnter()
    }
    var method = "api"
    for url in urls {
      do {
        try FileManager.default.evictUbiquitousItem(at: url)
      } catch {
        method = "finder"
      }
    }
    if method == "finder" {
      print("AZIONE: in Finder, tasto destro su \(root)/\(directoryName) → Rimuovi download")
    }
    let deadline = Date().addingTimeInterval(evictionTimeout)
    while true {
      let pending = urls.filter { DatalessProbe.isDataless($0) != true }
      if pending.isEmpty { return method }
      guard Date() < deadline else {
        throw DatalessError.evictionTimeout(pending.map(\.lastPathComponent))
      }
      Thread.sleep(forTimeInterval: 1)
    }
  }

  /// Vero se tutti i file risultano caricati entro `timeout`; `nil` appena un file non risponde
  /// alla chiave; falso alla scadenza.
  static func waitForUploads(_ urls: [URL], timeout: TimeInterval) -> Bool? {
    let deadline = Date().addingTimeInterval(timeout)
    while true {
      var allUploaded = true
      for url in urls {
        var fresh = url
        fresh.removeAllCachedResourceValues()
        guard
          let uploaded = try? fresh.resourceValues(forKeys: [.ubiquitousItemIsUploadedKey])
            .ubiquitousItemIsUploaded
        else { return nil }
        allUploaded = allUploaded && uploaded
      }
      if allUploaded { return true }
      guard Date() < deadline else { return false }
      Thread.sleep(forTimeInterval: 2)
    }
  }

  // MARK: - Esecuzione

  /// `dataless run`: le operazioni O0–O6 su ogni file, nell'ordine del piano, con una riga
  /// `PROVA <classe> <op> #<n> trasferito=sì|no deltaByte=… errore=…` per ripetizione; poi, su
  /// Drive, la variante `materialize-off` (stessa riga, più `politica=materialize-off`).
  ///
  /// Prima di ogni operazione verifica che i 24 file ci siano e, su Drive, che siano `dataless`:
  /// altrimenti stampa `PREPARAZIONE_MANCANTE <file>` per ciascuno e lancia.
  ///
  /// I segnali di distinguibilità si leggono, su Drive, sul primo file di `O6-read-content` prima
  /// di qualsiasi operazione, quando nessuna prova lo ha ancora toccato; su SMB si registra il
  /// segnale di classe `volumeIsLocal`.
  ///
  /// - Parameters:
  ///   - idleDuration: la durata di `O0-idle`.
  ///   - driveSettle: la pausa di Drive prima di rileggere `SF_DATALESS`.
  /// - Throws: `DatalessError.notApplicable` per le altre classi; `TrialError`;
  ///   `DatalessError.preparationMissing`; `MountControlError` se un rimontaggio SMB fallisce.
  public static func run(
    volumeClass: VolumeClass, config: VolumeConfig,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment,
    idleDuration: TimeInterval = idleDuration, driveSettle: TimeInterval = driveSettle,
    print: (String) -> Void
  ) throws -> DatalessRunResult {
    guard volumeClass == .syncGDrive || volumeClass == .networkSMB else {
      throw DatalessError.notApplicable(volumeClass)
    }
    let classConfig = try TrialSupport.verifiedConfig(
      volumeClass, config: config, allowVirtual: allowVirtual)
    let base = classConfig.rootURL.appending(path: directoryName, directoryHint: .isDirectory)
    let preparation = try? MeasurementWriter.load(
      DatalessPreparation.self, from: DatalessPreparation.url(for: volumeClass))
    let isDrive = volumeClass == .syncGDrive

    let missing = slots.filter { slot in
      let url = base.appending(path: slot.relativePath, directoryHint: .notDirectory)
      return isDrive ? DatalessProbe.isDataless(url) != true : DatalessProbe.isDataless(url) == nil
    }
    guard missing.isEmpty else {
      for slot in missing { print("PREPARAZIONE_MANCANTE \(directoryName)/\(slot.relativePath)") }
      throw DatalessError.preparationMissing(missing.map(\.relativePath))
    }

    let bench = DatalessBench(
      volumeClass: volumeClass, config: config, base: base,
      sizeRoot: isDrive
        ? nil
        : try writingRoot(classConfig).appending(path: directoryName, directoryHint: .isDirectory),
      allowVirtual: allowVirtual, idleDuration: idleDuration, driveSettle: driveSettle)

    let reference = slots.first { $0.op == .readContent && $0.policy == .default }!
    let referenceURL = base.appending(path: reference.relativePath, directoryHint: .notDirectory)
    let signals: [DatalessSignal]
    if isDrive {
      signals = DatalessProbe.signals(for: referenceURL, volumeClass: volumeClass)
    } else {
      var root = classConfig.rootURL
      root.removeAllCachedResourceValues()
      let isLocal = try? root.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal
      signals = [
        DatalessSignal(
          volumeClass: volumeClass.rawValue, signal: "volumeIsLocal", available: isLocal != nil,
          value: isLocal.map { $0 ? "true" : "false" } ?? TerminalLine.missing)
      ]
    }

    var trials: [DatalessTrial] = []
    let idle = try bench.idleTrial(observing: isDrive ? referenceURL : nil, print: print)
    trials.append(idle)
    let noise = percentile(idle.reps.compactMap { $0.bytesDelta.map(Double.init) }, 50) ?? 0
    let policies: [DatalessPolicy] = isDrive ? [.default, .materializeOff] : [.default]
    for policy in policies {
      for op in DatalessOp.fileOperations {
        let files = slots.filter { $0.op == op && $0.policy == policy }
        var reps: [DatalessRep] = []
        for (position, slot) in files.enumerated() {
          reps.append(
            try bench.rep(
              op, slot: slot, rep: position + 1, policy: policy, noise: noise, print: print))
        }
        trials.append(
          DatalessTrial(
            volumeClass: volumeClass.rawValue, op: op.rawValue, policy: policy, reps: reps))
      }
    }
    if isDrive {
      for index in trials.indices { trials[index].evictionMethod = preparation?.evictionMethod }
    }
    return DatalessRunResult(trials: trials, signals: signals)
  }

  /// Esegue l'operazione sul file (per O1, sulla sua cartella), con le cache dei valori dell'URL
  /// svuotate. Non scrive mai.
  public static func perform(_ op: DatalessOp, on file: URL) throws {
    var url = URL(filePath: file.fileSystemPath, directoryHint: .notDirectory)
    url.removeAllCachedResourceValues()
    switch op {
    case .idle:
      return
    case .enumerate:
      try enumerate(url.deletingLastPathComponent())
    case .stat:
      var status = Darwin.stat()
      guard lstat(url.fileSystemPath, &status) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
      _ = try url.resourceValues(forKeys: [
        .fileSizeKey, .contentModificationDateKey, .creationDateKey, .fileResourceTypeKey,
        .fileIdentifierKey, .volumeIdentifierKey,
      ])
    case .type:
      let values = try url.resourceValues(forKeys: [.contentTypeKey, .localizedTypeDescriptionKey])
      _ = (values.contentType, values.localizedTypeDescription)
    case .bookmark:
      _ = try url.bookmarkData()
    case .imageMetadata:
      let options = [kCGImageSourceShouldCache: false] as CFDictionary
      guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
        CGImageSourceCopyPropertiesAtIndex(source, 0, options) != nil
      else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: url]) }
    case .readContent:
      _ = try Data(contentsOf: url)
    }
  }

  /// Le chiavi dell'enumerazione di O1.
  public static let enumerationKeys: [URLResourceKey] = [
    .nameKey, .fileSizeKey, .contentModificationDateKey, .contentTypeKey, .fileIdentifierKey,
    .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
  ]

  /// O1: enumera la sola `directory`, senza discendere, leggendo le chiavi di ogni voce.
  static func enumerate(_ directory: URL) throws {
    let failure = FirstError()
    guard
      let enumerator = FileManager.default.enumerator(
        at: directory, includingPropertiesForKeys: enumerationKeys,
        options: [.skipsSubdirectoryDescendants, .skipsHiddenFiles],
        errorHandler: { _, error in
          failure.record(error)
          return true
        })
    else { throw CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: directory]) }
    for case let entry as URL in enumerator {
      _ = try entry.resourceValues(forKeys: Set(enumerationKeys))
    }
    if let error = failure.value { throw error }
  }

  /// Un errore descritto per intero (nel JSON) e in forma breve, senza spazi (nella riga `PROVA`).
  static func describe(_ error: Error) -> (full: String, short: String) {
    let nsError = error as NSError
    let short = "\(nsError.domain)#\(nsError.code)"
    return ("\(error.localizedDescription) [\(short)]", short)
  }
}

/// Il primo errore riportato dall'enumeratore, che lo segnala da una chiusura.
final class FirstError: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: Error?

  func record(_ error: Error) {
    lock.lock()
    defer { lock.unlock() }
    if stored == nil { stored = error }
  }

  var value: Error? {
    lock.lock()
    defer { lock.unlock() }
    return stored
  }
}

/// Lo stato di una esecuzione di `dataless run` su una classe.
struct DatalessBench {
  let volumeClass: VolumeClass
  let config: VolumeConfig
  /// `<radice>/dataless`, vista dal client.
  let base: URL
  /// Per SMB: `<cartella condivisa>/spike02/dataless`, da cui si legge la dimensione senza traffico.
  let sizeRoot: URL?
  let allowVirtual: Bool
  let idleDuration: TimeInterval
  let driveSettle: TimeInterval

  var isDrive: Bool { volumeClass == .syncGDrive }

  /// `O0-idle`: nessuna operazione per `idleDuration`. Su SMB il delta di `lo0` è il rumore; su
  /// Drive si osserva `SF_DATALESS` di `observing`, che nessuna operazione tocca.
  func idleTrial(observing: URL?, print: (String) -> Void) throws -> DatalessTrial {
    var reps: [DatalessRep] = []
    for rep in 1...DatalessTrials.idleRepetitions {
      var result = DatalessRep(
        rep: rep, file: observing?.lastPathComponent ?? "-",
        sizeBytes: observing.flatMap(DatalessProbe.logicalSize) ?? 0)
      if isDrive {
        result.datalessBefore = observing.flatMap(DatalessProbe.isDataless)
        Thread.sleep(forTimeInterval: idleDuration)
        result.datalessAfter = observing.flatMap(DatalessProbe.isDataless)
        result.transferred = result.datalessBefore == true && result.datalessAfter == false
      } else {
        try remount()
        let before = TrafficCounter.loopbackBytes().inBytes
        Thread.sleep(forTimeInterval: idleDuration)
        let after = TrafficCounter.loopbackBytes().inBytes
        result.bytesDelta = Int64(TrafficCounter.delta(from: before, to: after))
      }
      reps.append(result)
      print(line(DatalessOp.idle, result, policy: .default))
    }
    return DatalessTrial(
      volumeClass: volumeClass.rawValue, op: DatalessOp.idle.rawValue, policy: .default,
      reps: reps)
  }

  /// Una ripetizione di un'operazione su un file dedicato.
  func rep(
    _ op: DatalessOp, slot: DatalessTrials.Slot, rep: Int, policy: DatalessPolicy, noise: Double,
    print: (String) -> Void
  ) throws -> DatalessRep {
    let url = base.appending(path: slot.relativePath, directoryHint: .notDirectory)
    var size = DatalessProbe.logicalSize(url) ?? 0
    if let sizeRoot {
      size =
        DatalessProbe.logicalSize(
          sizeRoot.appending(path: slot.relativePath, directoryHint: .notDirectory)) ?? size
    }
    var result = DatalessRep(rep: rep, file: url.lastPathComponent, sizeBytes: size)
    func act() {
      do {
        if policy == .materializeOff {
          try DatalessProbe.withMaterializationOff { try DatalessTrials.perform(op, on: url) }
        } else {
          try DatalessTrials.perform(op, on: url)
        }
      } catch {
        result.error = DatalessTrials.describe(error).full
      }
    }
    if isDrive {
      result.datalessBefore = DatalessProbe.isDataless(url)
      act()
      Thread.sleep(forTimeInterval: driveSettle)
      result.datalessAfter = DatalessProbe.isDataless(url)
      result.transferred = result.datalessBefore == true && result.datalessAfter == false
    } else {
      try remount()
      let before = TrafficCounter.loopbackBytes().inBytes
      act()
      let after = TrafficCounter.loopbackBytes().inBytes
      let delta = Int64(TrafficCounter.delta(from: before, to: after)) - Int64(noise.rounded())
      result.bytesDelta = delta
      result.transferred = Double(delta) >= DatalessTrials.transferFraction * Double(size)
    }
    print(line(op, result, policy: policy))
    return result
  }

  /// Il rimontaggio SMB prima di un'operazione, per avere la cache fredda.
  func remount() throws {
    _ = try MountControl.cycle(for: volumeClass, config: config, allowVirtual: allowVirtual)
  }

  /// La riga `PROVA <classe> <op> #<n> trasferito=… deltaByte=… errore=… [politica=…]`.
  func line(_ op: DatalessOp, _ rep: DatalessRep, policy: DatalessPolicy) -> String {
    var fields = [
      ("trasferito", TerminalLine.yesNo(rep.transferred)),
      ("deltaByte", rep.bytesDelta.map { "\($0)" } ?? TerminalLine.missing),
      ("errore", rep.error.map { _ in shortError(rep) } ?? "no"),
    ]
    if policy == .materializeOff { fields.append(("politica", policy.rawValue)) }
    return TerminalLine.prova(
      volumeClass: volumeClass.rawValue, trial: op.rawValue, rep: rep.rep, fields: fields)
  }

  /// La forma breve dell'errore registrato: il `[dominio#codice]` finale del testo intero.
  func shortError(_ rep: DatalessRep) -> String {
    guard let error = rep.error, let open = error.lastIndex(of: "["), error.hasSuffix("]") else {
      return "sì"
    }
    return String(error[error.index(after: open)..<error.index(before: error.endIndex)])
  }
}
