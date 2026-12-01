import Foundation

/// La configurazione di una classe di volume, scritta da `fsbench configure`.
public struct ClassConfig: Codable, Sendable, Equatable {
  public var volumeClass: VolumeClass
  /// La radice delle prove: il banco crea, rinomina e cancella solo qui sotto.
  public var root: String
  /// Il punto di montaggio, per `network-smb` (`<dati>/mnt-smb`).
  public var mountPoint: String?
  /// La cartella condivisa vista dal lato del server, per `network-smb`.
  public var backingDir: String?
  /// `smb://<utente>@127.0.0.1/<condivisione>`, senza password.
  public var smbURL: String?
  /// `DeviceIdentifier` del volume alla configurazione, per le classi esterne.
  public var deviceIdentifier: String?

  public init(
    volumeClass: VolumeClass, root: String, mountPoint: String? = nil, backingDir: String? = nil,
    smbURL: String? = nil, deviceIdentifier: String? = nil
  ) {
    self.volumeClass = volumeClass
    self.root = root
    self.mountPoint = mountPoint
    self.backingDir = backingDir
    self.smbURL = smbURL
    self.deviceIdentifier = deviceIdentifier
  }

  /// La radice come URL di directory.
  public var rootURL: URL {
    URL(filePath: root, directoryHint: .isDirectory)
  }
}

/// La configurazione locale delle classi di volume, in `ProbePaths.volumesConfig`
/// (`.data/volumes.json`, non versionata). Non contiene mai password.
public struct VolumeConfig: Codable, Sendable, Equatable {
  /// Una voce per classe configurata, nell'ordine di `VolumeClass.allCases`.
  public var classes: [ClassConfig]

  public init(classes: [ClassConfig] = []) {
    self.classes = classes
  }

  /// La configurazione di `volumeClass`, se presente.
  public subscript(volumeClass: VolumeClass) -> ClassConfig? {
    classes.first { $0.volumeClass == volumeClass }
  }

  /// Aggiunge o sostituisce la configurazione della sua classe, mantenendo l'ordine delle classi.
  public mutating func set(_ config: ClassConfig) {
    classes.removeAll { $0.volumeClass == config.volumeClass }
    classes.append(config)
    classes.sort {
      VolumeClass.allCases.firstIndex(of: $0.volumeClass)!
        < VolumeClass.allCases.firstIndex(of: $1.volumeClass)!
    }
  }

  /// Rilegge `ProbePaths.volumesConfig`; una configurazione assente è vuota.
  public static func load() throws -> VolumeConfig {
    let url = ProbePaths.volumesConfig
    guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
      return VolumeConfig()
    }
    return try MeasurementWriter.load(VolumeConfig.self, from: url)
  }

  /// Scrive `ProbePaths.volumesConfig`, creando la directory dei dati.
  public func save() throws {
    let url = ProbePaths.volumesConfig
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try MeasurementWriter.jsonData(self).write(to: url, options: .atomic)
  }
}

extension URL {
  /// Percorso del file system, senza codifica percentuale e senza la barra finale che
  /// `path(percentEncoded:)` aggiunge agli URL di directory: `/a/b/spike02`, non `/a/b/spike02/`.
  /// Copiato da `Spikes/04-crash-recovery`, non importato.
  public var fileSystemPath: String {
    var path = self.path(percentEncoded: false)
    while path.count > 1, path.hasSuffix("/") { path.removeLast() }
    return path
  }
}
