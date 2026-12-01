import Darwin
import Foundation

/// L'esito della guardia di una classe di volume.
public enum GuardOutcome: Sendable, Equatable {
  /// Il volume è quello della classe. `testOnly` è vero se è stato accettato solo per l'eccezione
  /// dei test (`FSBENCH_TEST_ALLOW_VIRTUAL=1` su un'immagine disco): il `PartialRun` porta allora
  /// `testOnly: true`.
  case ok(testOnly: Bool)
  /// Il volume non è quello della classe: il banco non agisce, e il motivo si stampa.
  case refused(String)

  /// Vero per `.ok`, con o senza eccezione.
  public var isOK: Bool {
    if case .ok = self { return true }
    return false
  }

  /// Vero se l'accettazione dipende dall'eccezione dei test.
  public var testOnly: Bool {
    if case .ok(let testOnly) = self { return testOnly }
    return false
  }

  /// Il campo `guardia=` della riga `VOLUME`: `ok`, oppure il motivo del rifiuto.
  public var terminalValue: String {
    switch self {
    case .ok: "ok"
    case .refused(let reason): reason
    }
  }
}

/// Le guardie delle classi di volume: il banco crea, rinomina e cancella **solo** sotto la radice
/// di prova della classe, e si rifiuta di agire su un volume che non è quello della classe.
public enum VolumeGuard {
  /// La variabile d'ambiente dell'eccezione dei test: con valore `1`, un'immagine disco è
  /// accettata come disco fisico delle classi esterne, e la misura diventa `testOnly`.
  public static let allowVirtualVariable = "FSBENCH_TEST_ALLOW_VIRTUAL"
  /// Il `BusProtocol` di un'immagine disco.
  public static let diskImageBusProtocol = "Disk Image"
  /// Il prefisso del file marcatore che la guardia di `network-smb` scrive e rimuove nella radice
  /// di prova. Gli eventi sul marcatore non sono misura: `EventTrials.flags(of:)` li esclude.
  public static let markerPrefix = ".fsbench-guardia-"

  /// Vero se `FSBENCH_TEST_ALLOW_VIRTUAL=1`. Si rilegge a ogni accesso con `getenv`.
  public static var allowVirtualFromEnvironment: Bool {
    guard let raw = getenv(allowVirtualVariable) else { return false }
    return String(cString: raw) == "1"
  }

  /// Applica la guardia della classe di `config` a ciò che `facts` ha osservato.
  ///
  /// - `apfs-local`: la radice sta sotto `<dati>/local/` e il formato è `apfs`;
  /// - `external-*`: nome del volume (`VolumeClass.expectedVolumeName`), formato, e sul **disco
  ///   fisico** `Internal ≠ true` e `BusProtocol ≠ Disk Image`; l'immagine disco è accettata solo
  ///   con `allowVirtual`, e allora l'esito è `.ok(testOnly: true)`;
  /// - `sync-gdrive`: la radice ha la forma
  ///   `~/Library/CloudStorage/GoogleDrive-*/My Drive/iMAGE-Surfer-Spike02`;
  /// - `network-smb`: formato `smbfs`, `volumeIsLocal == false`, e un file marcatore scritto nella
  ///   radice attraverso il montaggio compare in `<backingDir>/spike02`. Il marcatore si rimuove
  ///   subito dopo.
  public static func check(
    _ volumeClass: VolumeClass, config: ClassConfig, facts: VolumeInspection,
    allowVirtual: Bool = allowVirtualFromEnvironment
  ) -> GuardOutcome {
    guard config.volumeClass == volumeClass else {
      return .refused(
        "configurazione di \(config.volumeClass.rawValue) usata per \(volumeClass.rawValue)")
    }
    switch volumeClass {
    case .apfsLocal: return checkLocal(config: config, facts: facts.facts)
    case .externalAPFS, .externalExFAT:
      return checkExternal(volumeClass, facts: facts, allowVirtual: allowVirtual)
    case .syncGDrive: return checkDrive(config: config)
    case .networkSMB: return checkSMB(config: config, facts: facts)
    }
  }

  /// Ispeziona la radice di `config` e applica la guardia.
  ///
  /// Per `sync-gdrive` vale prima una precondizione: il servizio «Google Drive» deve essere in
  /// esecuzione (`driveRunning`, di norma `pgrep -x "Google Drive"`), altrimenti il rifiuto è
  /// `DriveControl.notRunningReason`. `driveRunning` non si consulta per le altre classi.
  ///
  /// Una radice non leggibile è poi rifiutata senza guardare il volume, con il motivo di
  /// `rootRefusalReason`: `radice assente` se non esiste, `radice non accessibile (permesso negato
  /// da macOS)` se macOS ne nega l'accesso.
  public static func verify(
    _ config: ClassConfig, allowVirtual: Bool = allowVirtualFromEnvironment,
    driveRunning: () -> Bool = DriveControl.live.isRunning
  ) -> (inspection: VolumeInspection, outcome: GuardOutcome) {
    let inspection = VolumeInspector.inspect(config)
    if config.volumeClass == .syncGDrive, !driveRunning() {
      return (inspection, .refused(DriveControl.notRunningReason))
    }
    guard inspection.rootPresent else {
      return (
        inspection, .refused(rootRefusalReason(root: config.root, errno: inspection.rootErrno))
      )
    }
    return (
      inspection,
      check(config.volumeClass, config: config, facts: inspection, allowVirtual: allowVirtual)
    )
  }

  /// Il motivo del rifiuto di una radice non leggibile, dall'`errno` dell'accesso
  /// (`VolumeInspector.rootAccessErrno`):
  ///
  /// - `EPERM`, `EACCES`: `radice non accessibile (permesso negato da macOS): <radice>`; per
  ///   esempio un montaggio SMB senza il permesso «Volumi di rete» di Privacy e sicurezza;
  /// - `ENOENT`: `radice assente: <radice>`;
  /// - `ENOTDIR`: `radice non è una cartella: <radice>`;
  /// - altro: `radice non leggibile (<strerror>): <radice>`; senza `errno`, `radice non leggibile`.
  public static func rootRefusalReason(root: String, errno code: Int32?) -> String {
    guard let code else { return "radice non leggibile: \(root)" }
    switch code {
    case EPERM, EACCES: return "radice non accessibile (permesso negato da macOS): \(root)"
    case ENOENT: return "radice assente: \(root)"
    case ENOTDIR: return "radice non è una cartella: \(root)"
    default: return "radice non leggibile (\(String(cString: strerror(code)))): \(root)"
    }
  }

  // MARK: - Regole per classe

  static func checkLocal(config: ClassConfig, facts: VolumeFacts) -> GuardOutcome {
    let local = canonicalPath(ProbePaths.dataDirectory.appending(path: "local").fileSystemPath)
    let root = canonicalPath(config.rootURL.fileSystemPath)
    guard root.hasPrefix(local + "/") else {
      return .refused("radice \(config.root) fuori da \(local)/")
    }
    guard facts.format == "apfs" else {
      return .refused("file system \(facts.format ?? TerminalLine.missing), atteso apfs")
    }
    return .ok(testOnly: false)
  }

  static func checkExternal(
    _ volumeClass: VolumeClass, facts inspection: VolumeInspection, allowVirtual: Bool
  ) -> GuardOutcome {
    let facts = inspection.facts
    let expectedName = volumeClass.expectedVolumeName ?? ""
    guard inspection.volumeName == expectedName else {
      return .refused(
        "nome del volume \(inspection.volumeName ?? TerminalLine.missing), atteso \(expectedName)")
    }
    let expectedFormat = volumeClass.expectedFormat ?? ""
    guard facts.format == expectedFormat else {
      return .refused(
        "file system \(facts.format ?? TerminalLine.missing), atteso \(expectedFormat)")
    }
    guard let physical = facts.physicalDisk, facts.isInternal != nil, facts.busProtocol != nil
    else {
      return .refused("disco fisico del volume non determinato")
    }
    guard facts.isInternal == false else {
      return .refused("il disco fisico \(physical) è interno (Internal = true)")
    }
    if facts.busProtocol == diskImageBusProtocol {
      guard allowVirtual else {
        return .refused(
          "il disco fisico \(physical) è un'immagine disco (BusProtocol = \(diskImageBusProtocol))"
        )
      }
      return .ok(testOnly: true)
    }
    return .ok(testOnly: false)
  }

  static func checkDrive(config: ClassConfig) -> GuardOutcome {
    let home = FileManager.default.homeDirectoryForCurrentUser.fileSystemPath
    let cloudStorage = (home as NSString).appendingPathComponent("Library/CloudStorage")
    let root = config.rootURL.standardizedFileURL.fileSystemPath
    let shape = "\(cloudStorage)/GoogleDrive-*/My Drive/\(VolumeClass.syncGDrive.rootName)"
    guard root.hasPrefix(cloudStorage + "/") else {
      return .refused("radice \(config.root) non ha la forma \(shape)")
    }
    let rest = String(root.dropFirst(cloudStorage.count + 1)).split(
      separator: "/", omittingEmptySubsequences: false)
    guard rest.count == 3, rest[0].hasPrefix("GoogleDrive-"), rest[0].count > 12,
      rest[1] == "My Drive", rest[2] == VolumeClass.syncGDrive.rootName
    else {
      return .refused("radice \(config.root) non ha la forma \(shape)")
    }
    return .ok(testOnly: false)
  }

  static func checkSMB(config: ClassConfig, facts inspection: VolumeInspection) -> GuardOutcome {
    let facts = inspection.facts
    guard facts.format == "smbfs" else {
      return .refused("file system \(facts.format ?? TerminalLine.missing), atteso smbfs")
    }
    guard facts.isLocal == false else {
      return .refused("volumeIsLocal = \(TerminalLine.yesNo(facts.isLocal)), atteso no")
    }
    guard let backingDir = config.backingDir else {
      return .refused("cartella condivisa non configurata")
    }
    let marker = "\(markerPrefix)\(UUID().uuidString)"
    let throughMount = config.rootURL.appending(path: marker, directoryHint: .notDirectory)
    let onServer = URL(filePath: backingDir, directoryHint: .isDirectory)
      .appending(path: VolumeClass.networkSMB.rootName, directoryHint: .isDirectory)
      .appending(path: marker, directoryHint: .notDirectory)
    do {
      try Data("fsbench\n".utf8).write(to: throughMount, options: .withoutOverwriting)
    } catch {
      return .refused("marcatore non scrivibile nella radice: \(error.localizedDescription)")
    }
    defer { try? FileManager.default.removeItem(at: throughMount) }
    guard FileManager.default.fileExists(atPath: onServer.fileSystemPath) else {
      return .refused("il marcatore scritto nel montaggio non compare in \(backingDir)")
    }
    return .ok(testOnly: false)
  }

  // MARK: - Supporto

  /// Il percorso assoluto con i link simbolici risolti: la parte esistente con `realpath`, il resto
  /// accodato così com'è (la radice può non esistere ancora).
  public static func canonicalPath(_ path: String) -> String {
    var existing = URL(filePath: path).standardizedFileURL.fileSystemPath
    var tail: [String] = []
    while existing != "/", !FileManager.default.fileExists(atPath: existing) {
      tail.insert((existing as NSString).lastPathComponent, at: 0)
      existing = (existing as NSString).deletingLastPathComponent
    }
    var resolved = existing
    if let real = realpath(existing, nil) {
      resolved = String(cString: real)
      free(real)
    }
    return tail.reduce(resolved) { ($0 as NSString).appendingPathComponent($1) }
  }
}
