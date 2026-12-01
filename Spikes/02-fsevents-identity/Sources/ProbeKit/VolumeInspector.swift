import CoreServices
import Darwin
import Foundation

/// Ciò che l'ispezione di un volume osserva: i `VolumeFacts` che la misura registra, più i dati
/// che servono alla guardia e allo smontaggio ma non entrano nella misura.
public struct VolumeInspection: Sendable, Equatable {
  public var facts: VolumeFacts
  /// Vero se la radice della classe esiste ed è una directory leggibile.
  public var rootPresent: Bool
  /// Con `rootPresent` falso, l'`errno` dell'accesso alla radice (`ENOENT` se non esiste, `EPERM`
  /// o `EACCES` se macOS lo nega), oppure `nil` se non determinato.
  public var rootErrno: Int32?
  /// Il percorso effettivamente ispezionato: la radice, oppure (in `configure`) il punto da cui la
  /// radice verrà creata.
  public var probedPath: String
  /// `statfs.f_mntonname` del percorso ispezionato.
  public var mountPoint: String?
  /// `diskutil info`: `VolumeName` del volume (solo classi esterne).
  public var volumeName: String?
  /// `diskutil info`: `DeviceIdentifier` del volume (solo classi esterne).
  public var deviceIdentifier: String?
  /// `diskutil info`: `ParentWholeDisk` del **volume**, che per APFS è il contenitore e non il
  /// disco fisico (solo classi esterne).
  public var volumeParentWholeDisk: String?

  public init(
    facts: VolumeFacts, rootPresent: Bool, probedPath: String, mountPoint: String? = nil,
    volumeName: String? = nil, deviceIdentifier: String? = nil,
    volumeParentWholeDisk: String? = nil, rootErrno: Int32? = nil
  ) {
    self.facts = facts
    self.rootPresent = rootPresent
    self.rootErrno = rootErrno
    self.probedPath = probedPath
    self.mountPoint = mountPoint
    self.volumeName = volumeName
    self.deviceIdentifier = deviceIdentifier
    self.volumeParentWholeDisk = volumeParentWholeDisk
  }
}

/// Ispezione di un volume di prova. Ogni valore non leggibile resta `nil`: l'ispezione non fallisce,
/// e la guardia decide.
public enum VolumeInspector {
  static let diskutil = "/usr/sbin/diskutil"
  static let smbutil = "/usr/bin/smbutil"
  /// Scadenza di una chiamata a `diskutil info` o `smbutil statshares`.
  static let commandTimeout: TimeInterval = 30
  /// Attesa massima dell'archivio FSEvents di un volume appena montato.
  public static let fsEventsSettleTimeout: TimeInterval = 5

  /// I `VolumeFacts` della radice di `config`.
  public static func facts(for config: ClassConfig) -> VolumeFacts {
    inspect(config).facts
  }

  /// Ispeziona la radice di `config`, oppure `path` se dato.
  ///
  /// - `URLResourceValues`: `volumeUUIDString`, `volumeLocalizedFormatDescription` (solo come
  ///   ripiego del formato), `volumeIsLocal`, `volumeIsInternal`, `volumeSupportsPersistentIDs`;
  /// - `statfs`: `f_fstypename` (il formato) e `f_mntonname`;
  /// - `FSEventsCopyUUIDForDevice(st_dev)`: un UUID ancora nullo dopo `fsEventsSettleTimeout`
  ///   diventa `nil`;
  /// - classi esterne: `diskutil info -plist` del volume, e poi del **disco fisico** raggiunto da
  ///   `APFSPhysicalStores[0].APFSPhysicalStore` → `ParentWholeDisk` per APFS, e direttamente dal
  ///   `ParentWholeDisk` del volume per gli altri formati. `Internal`, `BusProtocol`,
  ///   `VirtualOrPhysical`, `MediaName` e `SolidState` si leggono **solo** sul disco fisico;
  /// - `network-smb`: `SMB_VERSION` di `smbutil statshares -m <punto>`.
  public static func inspect(_ config: ClassConfig, probing path: URL? = nil) -> VolumeInspection {
    let rootPath = config.rootURL.fileSystemPath
    let probe = path?.fileSystemPath ?? rootPath
    var facts = VolumeFacts(volumeClass: config.volumeClass.rawValue, root: rootPath)
    var inspection = VolumeInspection(
      facts: facts, rootPresent: isReadableDirectory(rootPath), probedPath: probe)
    if !inspection.rootPresent { inspection.rootErrno = rootAccessErrno(rootPath) }

    var probeURL = URL(filePath: probe)
    probeURL.removeAllCachedResourceValues()
    let values = try? probeURL.resourceValues(forKeys: [
      .volumeUUIDStringKey, .volumeLocalizedFormatDescriptionKey, .volumeIsLocalKey,
      .volumeIsInternalKey, .volumeSupportsPersistentIDsKey,
    ])
    facts.volumeUUID = values?.volumeUUIDString
    facts.isLocal = values?.volumeIsLocal
    facts.isInternal = values?.volumeIsInternal
    facts.supportsPersistentIDs = values?.volumeSupportsPersistentIDs

    var info = statfs()
    if statfs(probe, &info) == 0 {
      facts.format = cString(info.f_fstypename)
      inspection.mountPoint = cString(info.f_mntonname)
    } else {
      facts.format = values?.volumeLocalizedFormatDescription
    }

    var status = stat()
    if stat(probe, &status) == 0 {
      facts.fsEventsStoreUUID = fsEventsStoreUUID(device: status.st_dev)
    }

    if config.volumeClass.isExternal, let mountPoint = inspection.mountPoint,
      let volume = diskInfo(mountPoint)
    {
      inspection.volumeName = volume["VolumeName"] as? String
      inspection.deviceIdentifier = volume["DeviceIdentifier"] as? String
      inspection.volumeParentWholeDisk = volume["ParentWholeDisk"] as? String
      if let physical = physicalDisk(ofVolume: volume) {
        facts.physicalDisk = physical
        if let disk = diskInfo(physical) {
          facts.isInternal = disk["Internal"] as? Bool
          facts.busProtocol = disk["BusProtocol"] as? String
          facts.virtualOrPhysical = disk["VirtualOrPhysical"] as? String
          facts.mediaName = disk["MediaName"] as? String
          facts.solidState = disk["SolidState"] as? Bool
        }
      }
    }

    if config.volumeClass == .networkSMB, facts.format == "smbfs",
      let mountPoint = inspection.mountPoint
    {
      facts.smbVersion = smbVersion(mountPoint: mountPoint)
    }

    inspection.facts = facts
    return inspection
  }

  // MARK: - Fonti

  /// `diskutil info -plist <target>` come dizionario, oppure `nil`.
  static func diskInfo(_ target: String) -> [String: Any]? {
    guard
      let result = try? ProcessRunner.run(
        diskutil, ["info", "-plist", target], timeout: commandTimeout),
      result.succeeded,
      let plist = try? PropertyListSerialization.propertyList(
        from: Data(result.stdout.utf8), format: nil)
    else { return nil }
    return plist as? [String: Any]
  }

  /// Il disco fisico che ospita il volume descritto da `volume` (`diskutil info` del volume).
  static func physicalDisk(ofVolume volume: [String: Any]) -> String? {
    if let stores = volume["APFSPhysicalStores"] as? [[String: Any]],
      let store = stores.first?["APFSPhysicalStore"] as? String
    {
      return diskInfo(store)?["ParentWholeDisk"] as? String
    }
    return volume["ParentWholeDisk"] as? String
  }

  /// L'UUID dell'archivio FSEvents del dispositivo, oppure `nil` se l'archivio è assente.
  ///
  /// `fseventsd` crea l'archivio di un volume appena montato in modo asincrono: con più volumi
  /// montati insieme, la prima lettura può essere nulla per qualche istante. Un valore nullo si
  /// rilegge quindi ogni 100 ms fino a `fsEventsSettleTimeout`, e solo allora diventa `nil`.
  static func fsEventsStoreUUID(device: dev_t) -> String? {
    let deadline = Date().addingTimeInterval(fsEventsSettleTimeout)
    while true {
      if let uuid = FSEventsCopyUUIDForDevice(device) {
        return CFUUIDCreateString(nil, uuid) as String?
      }
      guard Date() < deadline else { return nil }
      Thread.sleep(forTimeInterval: 0.1)
    }
  }

  /// `SMB_VERSION` di `smbutil statshares -m <mountPoint>`.
  static func smbVersion(mountPoint: String) -> String? {
    guard
      let result = try? ProcessRunner.run(
        smbutil, ["statshares", "-m", mountPoint], timeout: commandTimeout),
      result.succeeded
    else { return nil }
    return parseSMBVersion(result.stdout)
  }

  /// L'ultimo campo della riga `SMB_VERSION` dell'uscita di `smbutil statshares`.
  static func parseSMBVersion(_ output: String) -> String? {
    for line in output.split(separator: "\n") {
      let fields = line.split(whereSeparator: \.isWhitespace)
      if fields.first == "SMB_VERSION", fields.count > 1 { return String(fields.last!) }
    }
    return nil
  }

  /// Vero se `path` è una directory di cui si può leggere il contenuto.
  public static func isReadableDirectory(_ path: String) -> Bool {
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
      isDirectory.boolValue
    else { return false }
    return (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil
  }

  /// L'`errno` che impedisce di leggere la directory `path` (`stat`, poi `opendir`), `ENOTDIR` se
  /// non è una directory, oppure `nil` se si apre.
  public static func rootAccessErrno(_ path: String) -> Int32? {
    var status = stat()
    guard stat(path, &status) == 0 else { return errno }
    guard status.st_mode & S_IFMT == S_IFDIR else { return ENOTDIR }
    guard let directory = opendir(path) else { return errno }
    closedir(directory)
    return nil
  }

  /// Una stringa C a lunghezza fissa di `statfs`, fino al primo byte nullo.
  static func cString<T>(_ tuple: T) -> String {
    withUnsafeBytes(of: tuple) { bytes in
      String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
  }
}
