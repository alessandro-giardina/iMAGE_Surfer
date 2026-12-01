import Darwin
import Foundation
import NetFS

/// Errori del montaggio SMB.
public enum SMBMountError: Error, Equatable, CustomStringConvertible, LocalizedError {
  /// L'URL non ha la forma `smb://<utente>@<host>/<condivisione>`, o contiene una password.
  case invalidURL(String)
  /// Nessuna password: né `SPIKE02_SMB_PASSWORD` né il terminale.
  case missingPassword
  /// `NetFSMountURLSync` ha restituito un errore.
  case mountFailed(url: String, status: Int32)
  /// Dopo il montaggio, il punto di montaggio non è un volume `smbfs`.
  case notMounted(mountPoint: String)

  public var description: String {
    switch self {
    case .invalidURL(let reason): "URL SMB non valido: \(reason)"
    case .missingPassword:
      "password SMB assente: imposta \(SMBMount.passwordVariable) o eseguilo da un terminale"
    case .mountFailed(let url, let status):
      "NetFSMountURLSync fallito su \(url): stato \(status)"
        + (status > 0 ? " (\(String(cString: strerror(status))))" : "")
    case .notMounted(let mountPoint):
      "dopo il montaggio \(mountPoint) non è un volume smbfs"
    }
  }

  public var errorDescription: String? { description }
}

/// Montaggio e smontaggio del volume di rete SMB in loopback.
///
/// La password resta in memoria: non si scrive su disco, non si stampa, non passa negli argomenti
/// di un processo, e non sta nell'URL salvato in `volumes.json`.
public enum SMBMount {
  /// La variabile d'ambiente da cui si legge la password, prima di chiederla al terminale.
  public static let passwordVariable = "SPIKE02_SMB_PASSWORD"
  static let diskutil = "/usr/sbin/diskutil"

  /// Controlla la forma `smb://<utente>@<host>/<condivisione>`, senza password, e restituisce
  /// l'URL e l'utente.
  public static func parse(_ string: String) throws -> (url: URL, user: String) {
    guard let components = URLComponents(string: string), components.scheme == "smb" else {
      throw SMBMountError.invalidURL("lo schema deve essere smb://")
    }
    guard components.password == nil else {
      throw SMBMountError.invalidURL("l'URL non deve contenere la password")
    }
    guard let user = components.user, !user.isEmpty else {
      throw SMBMountError.invalidURL("manca l'utente (smb://<utente>@…)")
    }
    guard let host = components.host, !host.isEmpty else {
      throw SMBMountError.invalidURL("manca l'host")
    }
    let share = components.path.split(separator: "/")
    guard share.count == 1 else {
      throw SMBMountError.invalidURL("serve una sola condivisione (smb://…/<condivisione>)")
    }
    guard let url = components.url else { throw SMBMountError.invalidURL(string) }
    return (url, user)
  }

  /// Monta `url` esattamente su `mountPoint` con `NetFSMountURLSync`, con l'utente dell'URL e la
  /// password passata in memoria. Opzioni di apertura: nessuna interfaccia di autenticazione, e
  /// montaggio in loopback consentito; opzioni di montaggio: `kNetFSMountAtMountDirKey = true`.
  public static func mount(url: URL, at mountPoint: URL, password: String) throws {
    let (parsed, user) = try parse(url.absoluteString)
    try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
    let openOptions = NSMutableDictionary()
    openOptions[kNAUIOptionKey] = kNAUIOptionNoUI
    openOptions[kNetFSAllowLoopbackKey] = true
    let mountOptions = NSMutableDictionary()
    mountOptions[kNetFSMountAtMountDirKey] = true
    var mountPoints: Unmanaged<CFArray>?
    let status = NetFSMountURLSync(
      parsed as CFURL, mountPoint as CFURL, user as CFString, password as CFString,
      openOptions as CFMutableDictionary, mountOptions as CFMutableDictionary, &mountPoints)
    mountPoints?.release()
    guard status == 0 else {
      throw SMBMountError.mountFailed(url: parsed.absoluteString, status: status)
    }
    var info = statfs()
    guard statfs(mountPoint.fileSystemPath, &info) == 0,
      VolumeInspector.cString(info.f_fstypename) == "smbfs"
    else {
      throw SMBMountError.notMounted(mountPoint: mountPoint.fileSystemPath)
    }
  }

  /// La password SMB: `SPIKE02_SMB_PASSWORD` se impostata e non vuota, altrimenti
  /// `getpass("Password SMB: ")` dal terminale.
  public static func password() throws -> String {
    if let raw = getenv(passwordVariable), raw.pointee != 0 {
      return String(cString: raw)
    }
    guard let typed = getpass("Password SMB: ") else { throw SMBMountError.missingPassword }
    let value = String(cString: typed)
    guard !value.isEmpty else { throw SMBMountError.missingPassword }
    return value
  }

  /// Vero se `mountPoint` è oggi un volume `smbfs` montato esattamente lì.
  public static func isMounted(at mountPoint: URL) -> Bool {
    var info = statfs()
    guard statfs(mountPoint.fileSystemPath, &info) == 0 else { return false }
    return VolumeInspector.cString(info.f_fstypename) == "smbfs"
      && VolumeInspector.cString(info.f_mntonname)
        == VolumeGuard.canonicalPath(mountPoint.fileSystemPath)
  }

  /// Smonta il volume su `mountPoint` con `diskutil unmount`.
  public static func unmount(at mountPoint: URL, timeout: TimeInterval = 60) throws {
    try ProcessRunner.runChecked(
      diskutil, ["unmount", mountPoint.fileSystemPath], timeout: timeout)
  }
}
