import Dispatch
import Foundation

extension EnumerationCost {
  /// Le copie della fixture piccola in `enum/`.
  public static let fileCount = 1000
  /// Le ripetizioni predefinite.
  public static let defaultRepetitions = 5
  /// Il nome della cartella, sotto la radice di prova.
  public static let directoryName = "enum"
  /// Le chiavi del catalogo lette per ogni file.
  public static let catalogKeys: [URLResourceKey] = [
    .nameKey, .fileSizeKey, .contentModificationDateKey, .contentTypeKey, .fileIdentifierKey,
  ]

  /// Misura il costo di enumerazione di `enum/` sulla classe (AC-4).
  ///
  /// Crea in `<radice>/enum/` le copie mancanti di `fixtures/IMG_0001.jpg`, `E0001.jpg` …
  /// `E1000.jpg` (per SMB dal lato del server, in `<cartella condivisa>/spike02/enum/`). Poi, per
  /// ogni ripetizione (rimontando il volume per SMB, per avere la cache fredda), misura con
  /// `DispatchTime` l'enumerazione con le chiavi del catalogo, `.skipsSubdirectoryDescendants` e
  /// `.skipsHiddenFiles`, leggendo davvero ogni valore. Stampa
  /// `PROVA <classe> enumeration #<n> file=<k> ms=<x>` per ripetizione.
  ///
  /// - Returns: i campioni in ms, con p50 e p95 (nearest-rank).
  /// - Throws: `TrialError` se la classe non è configurata o la guardia rifiuta; l'errore della
  ///   copia, dell'enumerazione o di un rimontaggio.
  public static func run(
    volumeClass: VolumeClass, config: VolumeConfig, repetitions: Int = defaultRepetitions,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment,
    print: (String) -> Void = { _ in }
  ) throws -> EnumerationCost {
    let classConfig = try TrialSupport.verifiedConfig(
      volumeClass, config: config, allowVirtual: allowVirtual)
    let writeRoot =
      volumeClass == .networkSMB ? try DatalessTrials.writingRoot(classConfig) : classConfig.rootURL
    try ensureCopies(in: writeRoot.appending(path: directoryName, directoryHint: .isDirectory))
    let directory = classConfig.rootURL.appending(path: directoryName, directoryHint: .isDirectory)

    var samples: [Double] = []
    var files = 0
    for rep in 1...max(repetitions, 1) {
      if volumeClass == .networkSMB {
        _ = try MountControl.cycle(for: volumeClass, config: config, allowVirtual: allowVirtual)
      }
      let start = DispatchTime.now().uptimeNanoseconds
      files = try enumerate(directory)
      let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
      samples.append(elapsed)
      print(
        TerminalLine.prova(
          volumeClass: volumeClass.rawValue, trial: "enumeration", rep: rep,
          fields: [("file", "\(files)"), ("ms", EventTrials.format(elapsed))]))
    }
    return EnumerationCost(
      volumeClass: volumeClass.rawValue, files: files, samplesMs: samples,
      p50Ms: percentile(samples, 50) ?? 0, p95Ms: percentile(samples, 95) ?? 0)
  }

  /// `E<nnnn>.jpg`.
  static func fileName(_ index: Int) -> String {
    let digits = String(index)
    return "E" + String(repeating: "0", count: max(0, 4 - digits.count)) + digits + ".jpg"
  }

  /// Crea le copie mancanti della fixture in `directory`.
  static func ensureCopies(in directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for index in 1...fileCount {
      let url = directory.appending(path: fileName(index), directoryHint: .notDirectory)
      if FileManager.default.fileExists(atPath: url.fileSystemPath) { continue }
      try FileManager.default.copyItem(at: TrialSupport.fixtureImage, to: url)
    }
  }

  /// Enumera `directory` senza discendere, leggendo ogni chiave del catalogo; restituisce il
  /// numero di voci.
  static func enumerate(_ directory: URL) throws -> Int {
    let failure = FirstError()
    guard
      let enumerator = FileManager.default.enumerator(
        at: directory, includingPropertiesForKeys: catalogKeys,
        options: [.skipsSubdirectoryDescendants, .skipsHiddenFiles],
        errorHandler: { _, error in
          failure.record(error)
          return true
        })
    else { throw CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: directory]) }
    var count = 0
    var checksum = 0
    for case let entry as URL in enumerator {
      let values = try entry.resourceValues(forKeys: Set(catalogKeys))
      checksum &+= (values.name?.count ?? 0) &+ (values.fileSize ?? 0)
      checksum &+= values.contentModificationDate.map { Int($0.timeIntervalSince1970) } ?? 0
      checksum &+= values.contentType?.identifier.count ?? 0
      checksum &+= values.fileIdentifier.map { Int(truncatingIfNeeded: $0) } ?? 0
      count += 1
    }
    if let error = failure.value { throw error }
    withExtendedLifetime(checksum) {}
    return count
  }
}
