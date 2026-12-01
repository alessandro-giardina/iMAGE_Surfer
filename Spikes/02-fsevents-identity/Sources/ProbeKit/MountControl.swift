import Darwin
import Foundation

/// L'esito di un ciclo di smontaggio e rimontaggio.
public struct CycleResult: Sendable, Equatable {
  /// Durata dello smontaggio (per `sync-gdrive`: chiusura dell'app fino all'uscita del processo).
  public var unmountMs: Double
  /// Durata del rimontaggio, fino alla radice di nuovo leggibile.
  public var remountMs: Double
  /// I fatti del volume dopo il rimontaggio.
  public var facts: VolumeFacts
  /// Vero se la guardia, riverificata dopo il rimontaggio, ha accettato solo per l'eccezione dei
  /// test.
  public var testOnly: Bool
  /// Tentativi di smontaggio fino a quello riuscito (1 se è riuscito il primo): `diskutil unmount`,
  /// oppure per `sync-gdrive` 1 con la chiusura via `osascript` e 2 con il ripiego su `SIGTERM`.
  /// `unmountMs` misura solo il tentativo riuscito.
  public var unmountAttempts: Int
  /// Solo `sync-gdrive`: il metodo con cui «Google Drive» è uscito.
  public var quitMethod: DriveControl.QuitMethod?
  /// Solo `sync-gdrive`: vero se l'attesa dei caricamenti prima della chiusura è scaduta.
  public var uploadWaitTimedOut: Bool?

  public init(
    unmountMs: Double, remountMs: Double, facts: VolumeFacts, testOnly: Bool,
    unmountAttempts: Int = 1, quitMethod: DriveControl.QuitMethod? = nil,
    uploadWaitTimedOut: Bool? = nil
  ) {
    self.unmountMs = unmountMs
    self.remountMs = remountMs
    self.facts = facts
    self.testOnly = testOnly
    self.unmountAttempts = unmountAttempts
    self.quitMethod = quitMethod
    self.uploadWaitTimedOut = uploadWaitTimedOut
  }

  /// Solo `sync-gdrive`: `chiusura=osascript|sigterm attesaCaricamenti=ok|scaduta`, da dichiarare
  /// nelle note delle prove; `nil` per le altre classi.
  public var driveQuitNote: String? {
    guard let quitMethod else { return nil }
    let uploads = uploadWaitTimedOut == true ? "scaduta" : "ok"
    return "chiusura=\(quitMethod.rawValue) attesaCaricamenti=\(uploads)"
  }
}

/// Errori del ciclo di smontaggio e rimontaggio.
public enum MountControlError: Error, Equatable, CustomStringConvertible, LocalizedError {
  /// Il ciclo non si applica alla classe; il motivo finisce nella cella (`non-applicabile`).
  case notApplicable(String)
  /// Il ciclo non è riuscito: la classe non è configurata, la guardia rifiuta, un comando fallisce
  /// o un'attesa scade.
  case failed(String)

  public var description: String {
    switch self {
    case .notApplicable(let reason): "non applicabile: \(reason)"
    case .failed(let reason): reason
    }
  }

  public var errorDescription: String? { description }
}

/// Smontaggio e rimontaggio per classe di volume, secondo la tabella del piano:
///
/// | Classe | Smontaggio | Rimontaggio |
/// |---|---|---|
/// | `apfs-local` | non applicabile | non applicabile |
/// | `external-*` | `diskutil unmount <punto>` | `diskutil mount <DeviceIdentifier>` |
/// | `network-smb` | `diskutil unmount <punto>` | `NetFSMountURLSync` su `<dati>/mnt-smb` |
/// | `sync-gdrive` | chiusura di «Google Drive» | `open -a "Google Drive"` |
///
/// Il ciclo di `sync-gdrive` è un **analogo dichiarato** dello smontaggio: il servizio di
/// sincronizzazione chiuso e riaperto.
public enum MountControl {
  /// Il motivo di non applicabilità di `apfs-local`.
  public static let localNotApplicableReason = "volume dati di sistema interno, non smontabile"
  /// Scadenza di `diskutil unmount` e `diskutil mount`.
  public static let diskutilTimeout: TimeInterval = 60
  /// Attesa massima della radice leggibile dopo un rimontaggio di esterni e SMB.
  public static let rootReadableTimeout: TimeInterval = 15
  /// Tentativi massimi di `diskutil unmount`: un servizio di sistema (Spotlight, `fseventsd`) può
  /// tenere il volume occupato per un istante, e lo smontaggio fallisce senza che il volume sia in
  /// uso dal banco.
  public static let unmountMaxAttempts = 5
  /// Pausa dopo il tentativo `n` fallito: `n × unmountBackoff`, in tutto al più 5 s.
  public static let unmountBackoff: TimeInterval = 0.5
  static let diskutil = "/usr/sbin/diskutil"

  /// Esegue un ciclo di smontaggio e rimontaggio del volume di `volumeClass`.
  ///
  /// Prima dello smontaggio la guardia verifica il volume; dopo il rimontaggio la guardia si
  /// riverifica e la radice deve essere di nuovo leggibile.
  ///
  /// - Parameter betweenPhases: eseguita a volume smontato, prima del rimontaggio, fuori dalle
  ///   durate misurate: le prove sugli eventi vi osservano i flag dello smontaggio.
  /// - Throws: `MountControlError.notApplicable` per `apfs-local`; `MountControlError.failed` se la
  ///   classe non è configurata, la guardia rifiuta, un comando fallisce o un'attesa scade.
  public static func cycle(
    for volumeClass: VolumeClass, config: VolumeConfig,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment, drive: DriveControl = .live,
    betweenPhases: () -> Void = {}
  ) throws -> CycleResult {
    if volumeClass == .apfsLocal { throw MountControlError.notApplicable(localNotApplicableReason) }
    guard let classConfig = config[volumeClass] else {
      throw MountControlError.failed("classe \(volumeClass.rawValue) non configurata")
    }
    let (before, outcome) = VolumeGuard.verify(
      classConfig, allowVirtual: allowVirtual, driveRunning: drive.isRunning)
    if case .refused(let reason) = outcome {
      throw MountControlError.failed("guardia prima dello smontaggio: \(reason)")
    }

    let phases: CyclePhases
    switch volumeClass {
    case .apfsLocal:
      throw MountControlError.notApplicable(localNotApplicableReason)
    case .externalAPFS, .externalExFAT:
      phases = try cycleExternal(classConfig, before: before, betweenPhases: betweenPhases)
    case .networkSMB:
      phases = try cycleSMB(classConfig, betweenPhases: betweenPhases)
    case .syncGDrive:
      phases = try cycleDrive(classConfig, drive: drive, betweenPhases: betweenPhases)
    }

    let (after, afterOutcome) = VolumeGuard.verify(
      classConfig, allowVirtual: allowVirtual, driveRunning: drive.isRunning)
    if case .refused(let reason) = afterOutcome {
      throw MountControlError.failed("guardia dopo il rimontaggio: \(reason)")
    }
    return CycleResult(
      unmountMs: phases.unmountMs, remountMs: phases.remountMs, facts: after.facts,
      testOnly: afterOutcome.testOnly, unmountAttempts: phases.unmountAttempts,
      quitMethod: phases.quitMethod, uploadWaitTimedOut: phases.uploadWaitTimedOut)
  }

  /// Le durate misurate di un ciclo, con i tentativi di smontaggio.
  struct CyclePhases {
    var unmountMs: Double
    var remountMs: Double
    var unmountAttempts: Int
    var quitMethod: DriveControl.QuitMethod? = nil
    var uploadWaitTimedOut: Bool? = nil
  }

  // MARK: - Per classe

  /// `diskutil unmount <punto>`, poi `diskutil mount <DeviceIdentifier>` letto prima dello
  /// smontaggio. Se il punto di montaggio non è sotto `/Volumes` (le immagini dei test), il
  /// rimontaggio lo ripete con `-mountPoint`, perché `diskutil mount` monterebbe sotto `/Volumes`.
  static func cycleExternal(
    _ config: ClassConfig, before: VolumeInspection, betweenPhases: () -> Void = {}
  ) throws -> CyclePhases {
    guard let mountPoint = before.mountPoint, let device = before.deviceIdentifier else {
      throw MountControlError.failed("punto di montaggio o DeviceIdentifier non letti")
    }
    let (unmountMs, attempts) = try unmountWithRetry(mountPoint)
    betweenPhases()
    let remountMs = try timed {
      try mountExternal(device: device, at: mountPoint)
      try waitUntil(timeout: rootReadableTimeout, what: "radice \(config.root) leggibile") {
        VolumeInspector.isReadableDirectory(config.root)
      }
    }
    return CyclePhases(unmountMs: unmountMs, remountMs: remountMs, unmountAttempts: attempts)
  }

  /// `diskutil mount <device>`, con `-mountPoint <punto>` se il punto non è sotto `/Volumes`.
  static func mountExternal(device: String, at mountPoint: String) throws {
    var mountArguments = ["mount"]
    if !mountPoint.hasPrefix("/Volumes/") { mountArguments += ["-mountPoint", mountPoint] }
    mountArguments.append(device)
    try diskutilChecked(mountArguments)
  }

  /// `diskutil unmount <punto>`, ritentato fino a `unmountMaxAttempts` volte con una pausa
  /// crescente. Un tentativo fallito dopo il quale il volume risulta comunque smontato vale come
  /// riuscito.
  ///
  /// - Returns: la durata del solo tentativo riuscito, in millisecondi, e il numero di tentativi.
  /// - Throws: `MountControlError.failed` con l'errore dell'ultimo tentativo.
  static func unmountWithRetry(_ mountPoint: String) throws -> (Double, Int) {
    var attempt = 1
    while true {
      let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
      do {
        try diskutilChecked(["unmount", mountPoint])
        return (elapsedMs(since: start), attempt)
      } catch {
        let elapsed = elapsedMs(since: start)
        if !isMountPoint(mountPoint) { return (elapsed, attempt) }
        guard attempt < unmountMaxAttempts else {
          throw MountControlError.failed(
            "smontaggio non riuscito dopo \(attempt) tentativi: \(error.localizedDescription)")
        }
      }
      Thread.sleep(forTimeInterval: unmountBackoff * Double(attempt))
      attempt += 1
    }
  }

  /// Vero se `path` è esattamente il punto di montaggio di un volume (`statfs.f_mntonname`).
  public static func isMountPoint(_ path: String) -> Bool {
    var info = statfs()
    guard statfs(path, &info) == 0 else { return false }
    let mounted = withUnsafeBytes(of: info.f_mntonname) {
      String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
    }
    return mounted == VolumeGuard.canonicalPath(path)
  }

  /// `diskutil unmount <punto>`, poi `SMBMount.mount` sullo stesso punto. La password si chiede
  /// prima dello smontaggio, così che l'attesa dell'utente non entri nella misura.
  static func cycleSMB(
    _ config: ClassConfig, betweenPhases: () -> Void = {}
  ) throws -> CyclePhases {
    guard let mountPoint = config.mountPoint, let smbURL = config.smbURL else {
      throw MountControlError.failed("punto di montaggio o URL SMB non configurati")
    }
    let mountURL = URL(filePath: mountPoint, directoryHint: .isDirectory)
    let url: URL
    let password: String
    do {
      url = try SMBMount.parse(smbURL).url
      password = try SMBMount.password()
    } catch {
      throw MountControlError.failed(error.localizedDescription)
    }
    let (unmountMs, attempts) = try unmountWithRetry(mountURL.fileSystemPath)
    betweenPhases()
    let remountMs = try timed {
      do {
        try SMBMount.mount(url: url, at: mountURL, password: password)
      } catch {
        throw MountControlError.failed(error.localizedDescription)
      }
      try waitUntil(timeout: rootReadableTimeout, what: "radice \(config.root) leggibile") {
        VolumeInspector.isReadableDirectory(config.root)
      }
    }
    return CyclePhases(unmountMs: unmountMs, remountMs: remountMs, unmountAttempts: attempts)
  }

  /// Attesa della fine dei caricamenti sotto la radice (≤ `drive.uploadWaitTimeout`, fuori dalle
  /// durate misurate); poi la chiusura di `quitDrive`; poi `open -a "Google Drive"` e attesa che la
  /// radice sia leggibile (≤ `drive.reopenTimeout`).
  ///
  /// Qualunque cosa accada, Drive resta in esecuzione: se la chiusura fallisce, o se fallisce la
  /// riapertura con il processo assente, `open -a` si ripete (con l'attesa della radice) prima che
  /// l'errore si propaghi. Senza il servizio, le prove successive misurerebbero un File Provider
  /// spento.
  static func cycleDrive(
    _ config: ClassConfig, drive: DriveControl = .live, betweenPhases: () -> Void = {}
  ) throws -> CyclePhases {
    let uploadsSettled = waitForDriveUploads(config.root, drive: drive)
    let quit: (ms: Double, method: DriveControl.QuitMethod)
    do {
      quit = try quitDrive(drive)
    } catch {
      throw MountControlError.failed(
        "\(error.localizedDescription); \(ensureDriveReopened(config, drive: drive))")
    }
    betweenPhases()
    do {
      let remountMs = try timed {
        try drive.open()
        try waitUntil(timeout: drive.reopenTimeout, what: "radice \(config.root) leggibile") {
          drive.isRootReadable(config.root)
        }
      }
      return CyclePhases(
        unmountMs: quit.ms, remountMs: remountMs,
        unmountAttempts: quit.method == .osascript ? 1 : 2,
        quitMethod: quit.method, uploadWaitTimedOut: !uploadsSettled)
    } catch {
      var reason = "riapertura di \(DriveControl.appName): \(error.localizedDescription)"
      if !drive.isRunning() { reason += "; \(ensureDriveReopened(config, drive: drive))" }
      throw MountControlError.failed(reason)
    }
  }

  /// Rilegge `drive.hasPendingUploads` ogni `drive.uploadPollInterval` finché è falso, al più
  /// `drive.uploadWaitTimeout` secondi.
  ///
  /// - Returns: vero se i caricamenti sono finiti, falso alla scadenza.
  static func waitForDriveUploads(_ root: String, drive: DriveControl) -> Bool {
    let deadline = Date().addingTimeInterval(drive.uploadWaitTimeout)
    while drive.hasPendingUploads(root) {
      guard Date() < deadline else { return false }
      drive.pause(drive.uploadPollInterval)
    }
    return true
  }

  /// Chiude Drive senza dipendere da un clic: un solo `drive.quit` (`osascript`) con l'uscita
  /// attesa per `drive.quitGrace`; se `osascript` fallisce (il dialogo di conferma, `-128`) o il
  /// processo è ancora vivo, `drive.terminate` (`SIGTERM`, nessun dialogo) e l'uscita attesa per
  /// `drive.quitTimeout`. `osascript` non si ripete, e `SIGKILL` non si usa.
  ///
  /// - Returns: la durata del solo tentativo riuscito, in millisecondi (`osascript` più l'attesa,
  ///   oppure `SIGTERM` più l'attesa), e il metodo.
  /// - Throws: `MountControlError.failed` se il processo non esce neppure dopo `SIGTERM`.
  static func quitDrive(_ drive: DriveControl) throws -> (Double, DriveControl.QuitMethod) {
    let app = DriveControl.appName
    let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    var quitFailure: String
    do {
      try drive.quit()
      do {
        try waitUntil(timeout: drive.quitGrace, what: "uscita di \(app) dopo osascript") {
          !drive.isRunning()
        }
        return (elapsedMs(since: start), .osascript)
      } catch {
        quitFailure = error.localizedDescription
      }
    } catch {
      quitFailure = error.localizedDescription
    }

    let termStart = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    do {
      try drive.terminate()
      try waitUntil(timeout: drive.quitTimeout, what: "uscita di \(app) dopo SIGTERM") {
        !drive.isRunning()
      }
      return (elapsedMs(since: termStart), .sigterm)
    } catch {
      quitFailure = quitFailure.replacingOccurrences(of: "\n", with: " ")
      throw MountControlError.failed(
        "chiusura di \(app) non riuscita dopo 2 tentativi (osascript: \(quitFailure); "
          + "SIGTERM: \(error.localizedDescription))")
    }
  }

  /// Riapre Drive e attende la radice leggibile, senza lanciare: il ripiego dopo un ciclo fallito.
  ///
  /// - Returns: l'esito, da accodare al motivo dell'errore del ciclo.
  static func ensureDriveReopened(_ config: ClassConfig, drive: DriveControl) -> String {
    do {
      try drive.open()
      try waitUntil(timeout: drive.reopenTimeout, what: "radice \(config.root) leggibile") {
        drive.isRootReadable(config.root)
      }
      return "\(DriveControl.appName) riaperto, radice leggibile"
    } catch {
      return "riapertura di \(DriveControl.appName) non riuscita: \(error.localizedDescription)"
    }
  }

  // MARK: - Supporto

  static func diskutilChecked(_ arguments: [String]) throws {
    try command(diskutil, arguments, timeout: diskutilTimeout)
  }

  static func command(_ executable: String, _ arguments: [String], timeout: TimeInterval = 60)
    throws
  {
    do {
      try ProcessRunner.runChecked(executable, arguments, timeout: timeout)
    } catch {
      throw MountControlError.failed(error.localizedDescription)
    }
  }

  /// Ripete `condition` ogni 200 ms finché è vera, al più `timeout` secondi.
  static func waitUntil(
    timeout: TimeInterval, what: String, _ condition: () -> Bool
  ) throws {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
      guard Date() < deadline else {
        throw MountControlError.failed("attesa scaduta dopo \(Int(timeout)) s: \(what)")
      }
      Thread.sleep(forTimeInterval: 0.2)
    }
  }

  /// La durata di `body` in millisecondi, sull'orologio monotono.
  static func timed(_ body: () throws -> Void) rethrows -> Double {
    let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    try body()
    return elapsedMs(since: start)
  }

  /// I millisecondi trascorsi da `start`, sull'orologio monotono `CLOCK_UPTIME_RAW`.
  static func elapsedMs(since start: UInt64) -> Double {
    Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1e6
  }
}
