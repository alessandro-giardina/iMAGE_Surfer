import Darwin
import Foundation

/// Errori della sonda sui file non materializzati.
public enum DatalessProbeError: Error, Equatable, CustomStringConvertible, LocalizedError {
  /// `setiopolicy_np` non ha restituito 0.
  case ioPolicy(value: Int32, errno: Int32)

  public var description: String {
    switch self {
    case .ioPolicy(let value, let code):
      "setiopolicy_np(\(DatalessProbe.ioPolicyType), \(DatalessProbe.ioPolicyScopeThread), "
        + "\(value)) fallita: \(String(cString: strerror(code)))"
    }
  }

  public var errorDescription: String? { description }
}

/// Sonda dei file non materializzati (`dataless`) di un File Provider, con le costanti di
/// `sys/stat.h` e `sys/resource.h` definite a mano (§ *Baseline* del piano).
public enum DatalessProbe {
  /// `SF_DATALESS` in `st_flags`: il contenuto del file non è sul disco.
  public static let datalessFlag: UInt32 = 0x4000_0000
  /// `IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES`.
  public static let ioPolicyType: Int32 = 3
  /// `IOPOL_SCOPE_THREAD`.
  public static let ioPolicyScopeThread: Int32 = 1
  /// `IOPOL_MATERIALIZE_DATALESS_FILES_OFF`.
  public static let materializeOff: Int32 = 1
  /// `IOPOL_MATERIALIZE_DATALESS_FILES_DEFAULT`, il valore che si ripristina.
  public static let materializeDefault: Int32 = 0

  /// Vero se `flags` (un `st_flags`) porta `SF_DATALESS`.
  public static func isDataless(flags: UInt32) -> Bool {
    flags & datalessFlag != 0
  }

  /// `SF_DATALESS` del file, letto con `lstat` (che non materializza); `nil` se `lstat` fallisce.
  public static func isDataless(_ url: URL) -> Bool? {
    var status = stat()
    guard lstat(url.fileSystemPath, &status) == 0 else { return nil }
    return isDataless(flags: status.st_flags)
  }

  /// `st_blocks` del file, letto con `lstat`; `nil` se `lstat` fallisce.
  public static func blocks(_ url: URL) -> Int64? {
    var status = stat()
    guard lstat(url.fileSystemPath, &status) == 0 else { return nil }
    return Int64(status.st_blocks)
  }

  /// La dimensione logica del file, letta con `lstat`; `nil` se `lstat` fallisce.
  public static func logicalSize(_ url: URL) -> Int64? {
    var status = stat()
    guard lstat(url.fileSystemPath, &status) == 0 else { return nil }
    return Int64(status.st_size)
  }

  /// I segnali che distinguono il file come non materializzato senza scaricarlo: `SF_DATALESS`,
  /// `st_blocks == 0`, `ubiquitousItemDownloadingStatus`, `isUbiquitousItem` e la dimensione
  /// logica. Un segnale che non si legge è `available: false`, con valore `n/d`.
  public static func signals(for url: URL, volumeClass: VolumeClass) -> [DatalessSignal] {
    var fresh = url
    fresh.removeAllCachedResourceValues()
    let values = try? fresh.resourceValues(forKeys: [
      .ubiquitousItemDownloadingStatusKey, .isUbiquitousItemKey,
    ])
    func signal(_ name: String, _ value: String?) -> DatalessSignal {
      DatalessSignal(
        volumeClass: volumeClass.rawValue, signal: name, available: value != nil,
        value: value ?? TerminalLine.missing)
    }
    return [
      signal("SF_DATALESS", isDataless(url).map { $0 ? "sì" : "no" }),
      signal("st_blocks==0", blocks(url).map { $0 == 0 ? "sì" : "no" }),
      signal(
        "ubiquitousItemDownloadingStatus", values?.ubiquitousItemDownloadingStatus?.rawValue),
      signal("isUbiquitousItem", values?.isUbiquitousItem.map { $0 ? "sì" : "no" }),
      signal("dimensioneLogica", logicalSize(url).map { "\($0)" }),
    ]
  }

  /// Esegue `body` con la materializzazione dei file `dataless` spenta sul thread corrente
  /// (`setiopolicy_np(3, 1, 1)`), e poi la riaccende (`setiopolicy_np(3, 1, 0)`), anche se `body`
  /// lancia. Un'operazione che richiede il contenuto fallisce invece di scaricarlo: l'errore è la
  /// prova che lo richiederebbe.
  ///
  /// - Throws: `DatalessProbeError.ioPolicy` se una delle due chiamate non restituisce 0; l'errore
  ///   di `body`.
  public static func withMaterializationOff<T>(_ body: () throws -> T) throws -> T {
    try setPolicy(materializeOff)
    var restored = false
    defer {
      if !restored { _ = setiopolicy_np(ioPolicyType, ioPolicyScopeThread, materializeDefault) }
    }
    let result = try body()
    restored = true
    try setPolicy(materializeDefault)
    return result
  }

  /// La politica di materializzazione corrente del thread (`getiopolicy_np(3, 1)`), o -1.
  public static func currentThreadPolicy() -> Int32 {
    getiopolicy_np(ioPolicyType, ioPolicyScopeThread)
  }

  static func setPolicy(_ value: Int32) throws {
    guard setiopolicy_np(ioPolicyType, ioPolicyScopeThread, value) == 0 else {
      throw DatalessProbeError.ioPolicy(value: value, errno: errno)
    }
  }
}
