import Darwin
import Foundation

/// Il campione delle primitive di identità di un file in un istante (AC-2).
///
/// Ogni valore non leggibile resta `nil`: un file assente dà un campione tutto nullo, e il verdetto
/// lo tratta come `perso` se la primitiva c'era prima. Il campione non è `Sendable` perché
/// l'identificatore di risorsa è un oggetto opaco, confrontabile con `isEqual` solo nello stesso
/// processo.
public struct IdentitySample {
  /// Il percorso letto.
  public var path: String
  /// `fileResourceIdentifierKey`: l'oggetto opaco, confrontato con `isEqual`.
  public var resourceId: (any NSObjectProtocol)?
  /// La `description` dell'identificatore di risorsa, per il JSON e la diagnostica.
  public var resourceIdDescription: String?
  /// `fileIdentifierKey`.
  public var fileId: UInt64?
  /// `documentIdentifierKey`: non nullo solo se il file ha `UF_TRACKED`.
  public var documentId: Int?
  /// `volumeUUIDStringKey`.
  public var volumeUUID: String?
  /// `st_ino` di `stat`.
  public var inode: UInt64?
  /// `st_dev` di `stat`.
  public var dev: Int32?
  /// SHA-256 esadecimale del contenuto.
  public var sha256: String?

  public init(
    path: String, resourceId: (any NSObjectProtocol)? = nil, resourceIdDescription: String? = nil,
    fileId: UInt64? = nil, documentId: Int? = nil, volumeUUID: String? = nil,
    inode: UInt64? = nil, dev: Int32? = nil, sha256: String? = nil
  ) {
    self.path = path
    self.resourceId = resourceId
    self.resourceIdDescription = resourceIdDescription ?? resourceId?.description
    self.fileId = fileId
    self.documentId = documentId
    self.volumeUUID = volumeUUID
    self.inode = inode
    self.dev = dev
    self.sha256 = sha256
  }

  /// `UF_TRACKED` di `sys/stat.h`: il file riceve un identificatore di documento.
  public static let ufTracked: UInt32 = 0x40

  /// Legge le primitive di `url`, dopo `removeAllCachedResourceValues()`.
  public static func capture(_ url: URL) -> IdentitySample {
    var fresh = URL(filePath: url.fileSystemPath, directoryHint: .notDirectory)
    fresh.removeAllCachedResourceValues()
    let values = try? fresh.resourceValues(forKeys: [
      .fileResourceIdentifierKey, .fileIdentifierKey, .documentIdentifierKey,
      .volumeUUIDStringKey,
    ])
    var sample = IdentitySample(
      path: fresh.fileSystemPath, resourceId: values?.fileResourceIdentifier,
      fileId: values?.fileIdentifier, documentId: values?.documentIdentifier,
      volumeUUID: values?.volumeUUIDString)
    var status = stat()
    if stat(fresh.fileSystemPath, &status) == 0 {
      sample.inode = UInt64(status.st_ino)
      sample.dev = status.st_dev
    }
    sample.sha256 = try? Fixtures.sha256Hex(ofFileAt: fresh)
    return sample
  }

  /// Copia `source` in `destination`, poi applica `UF_TRACKED` aggiungendolo ai flag esistenti.
  ///
  /// - Returns: `trackedFlagSet`, vero se `chflags` è riuscito. Un volume che non supporta il flag
  ///   (ExFAT) non è un errore: l'identificatore di documento risulterà `non-disponibile`.
  /// - Throws: se la copia fallisce.
  @discardableResult
  public static func prepareTrackedCopy(from source: URL, to destination: URL) throws -> Bool {
    try FileManager.default.copyItem(at: source, to: destination)
    var status = stat()
    guard stat(destination.fileSystemPath, &status) == 0 else { return false }
    return chflags(destination.fileSystemPath, status.st_flags | ufTracked) == 0
  }

  /// `bookmarkData()` di `url`.
  public static func bookmark(for url: URL) throws -> Data {
    try URL(filePath: url.fileSystemPath, directoryHint: .notDirectory).bookmarkData()
  }

  /// Risolve `bookmark` con `[.withoutUI, .withoutMounting]` e legge il digest del file risolto.
  /// Un bookmark `nil` (creazione fallita prima dello scenario) dà `.unavailable`.
  public static func resolve(bookmark: Data?, unavailableReason: String = "bookmark non creato")
    -> BookmarkResolution
  {
    guard let bookmark else { return .unavailable(unavailableReason) }
    var stale = false
    do {
      let resolved = try URL(
        resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil,
        bookmarkDataIsStale: &stale)
      return .resolved(
        path: resolved.fileSystemPath, sha256: try? Fixtures.sha256Hex(ofFileAt: resolved))
    } catch {
      return .failed(error.localizedDescription)
    }
  }
}

/// L'esito della risoluzione di un bookmark dopo lo scenario.
public enum BookmarkResolution: Sendable, Equatable {
  /// Il bookmark non esisteva prima dello scenario: la primitiva è `non-disponibile`.
  case unavailable(String)
  /// Il bookmark risolve a `path`, il cui contenuto ha digest `sha256` (`nil` se illeggibile).
  case resolved(path: String, sha256: String?)
  /// La risoluzione è fallita, con l'errore.
  case failed(String)
}
