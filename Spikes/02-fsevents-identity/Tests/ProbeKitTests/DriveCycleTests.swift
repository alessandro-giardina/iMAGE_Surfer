import Darwin
import Foundation
import Testing

@testable import ProbeKit

/// Un «Google Drive» finto: registra le chiamate e simula i guasti osservati nell'esecuzione reale,
/// senza toccare l'app, `osascript`, `pkill` né `~/Library/CloudStorage`.
private final class FakeDrive: @unchecked Sendable {
  private let lock = NSLock()
  private var state = State()

  struct State {
    var running = true
    var quits = 0
    var terminates = 0
    var opens = 0
    var rootReads = 0
    var uploadReads = 0
    var pauses: [TimeInterval] = []
  }

  /// `osascript` rifiuta la chiusura come Drive con il dialogo di conferma aperto.
  var quitRefuses = false
  /// `SIGTERM` non fa uscire il processo.
  var terminateIgnored = false
  /// `open -a` fallisce per le prime `failingOpens` chiamate.
  var failingOpens = 0
  /// Letture dei caricamenti che risultano ancora in corso; `nil` per sempre.
  var pendingUploadReads: Int? = 0

  static let refusal = MountControlError.failed(
    "comando fallito con stato 1: /usr/bin/osascript -e quit app \"Google Drive\"\n"
      + "stderr: execution error: Google Drive got an error: User canceled. (-128)")

  var snapshot: State { lock.withLock { state } }

  func control(
    uploadWaitTimeout: TimeInterval = 5, quitGrace: TimeInterval = 0.3,
    quitTimeout: TimeInterval = 0.3, reopenTimeout: TimeInterval = 0.3
  ) -> DriveControl {
    DriveControl(
      quit: { [self] in
        try lock.withLock {
          state.quits += 1
          if quitRefuses { throw Self.refusal }
          state.running = false
        }
      },
      terminate: { [self] in
        lock.withLock {
          state.terminates += 1
          if !terminateIgnored { state.running = false }
        }
      },
      isRunning: { [self] in lock.withLock { state.running } },
      open: { [self] in
        try lock.withLock {
          state.opens += 1
          if state.opens <= failingOpens {
            throw MountControlError.failed("comando fallito con stato 1: /usr/bin/open")
          }
          state.running = true
        }
      },
      isRootReadable: { [self] _ in
        lock.withLock {
          state.rootReads += 1
          return state.running
        }
      },
      hasPendingUploads: { [self] _ in
        lock.withLock {
          state.uploadReads += 1
          guard let pending = pendingUploadReads else { return true }
          return state.uploadReads <= pending
        }
      },
      pause: { [self] seconds in lock.withLock { state.pauses.append(seconds) } },
      uploadWaitTimeout: uploadWaitTimeout, uploadPollInterval: 2, quitGrace: quitGrace,
      quitTimeout: quitTimeout, reopenTimeout: reopenTimeout)
  }
}

@Suite("Ciclo di Google Drive e guardia di sync-gdrive")
struct DriveCycleTests {
  private static let config = ClassConfig(
    volumeClass: .syncGDrive, root: "/finto/GoogleDrive-test/My Drive/iMAGE-Surfer-Spike02")

  // MARK: - Chiusura

  @Test("osascript accettato: chiusura in un tentativo, nessun SIGTERM, una riapertura")
  func osascriptQuitSucceeds() throws {
    let fake = FakeDrive()
    var between = 0
    let phases = try MountControl.cycleDrive(
      Self.config, drive: fake.control(), betweenPhases: { between += 1 })
    let state = fake.snapshot
    #expect(phases.quitMethod == .osascript)
    #expect(phases.unmountAttempts == 1)
    #expect(phases.uploadWaitTimedOut == false)
    #expect(state.quits == 1)
    #expect(state.terminates == 0)
    #expect(state.opens == 1)
    #expect(state.running)
    #expect(between == 1)
  }

  @Test("osascript rifiutato con -128: un solo osascript, ripiego su SIGTERM, una riapertura")
  func refusedQuitFallsBackToSigterm() throws {
    let fake = FakeDrive()
    fake.quitRefuses = true
    let phases = try MountControl.cycleDrive(Self.config, drive: fake.control())
    let state = fake.snapshot
    #expect(phases.quitMethod == .sigterm)
    #expect(phases.unmountAttempts == 2)
    #expect(state.quits == 1, "osascript non si ripete: aprirebbe altri dialoghi")
    #expect(state.terminates == 1)
    #expect(state.opens == 1)
    #expect(state.running)

    let result = CycleResult(
      unmountMs: phases.unmountMs, remountMs: phases.remountMs,
      facts: VolumeFacts(volumeClass: "sync-gdrive", root: Self.config.root), testOnly: false,
      unmountAttempts: phases.unmountAttempts, quitMethod: phases.quitMethod,
      uploadWaitTimedOut: phases.uploadWaitTimedOut)
    #expect(result.driveQuitNote == "chiusura=sigterm attesaCaricamenti=ok")
  }

  @Test("il processo non esce neppure con SIGTERM: errore, e Drive è comunque riaperto")
  func quitFailureStillReopensDrive() {
    let fake = FakeDrive()
    fake.quitRefuses = true
    fake.terminateIgnored = true
    var between = 0
    #expect {
      try MountControl.cycleDrive(
        Self.config, drive: fake.control(), betweenPhases: { between += 1 })
    } throws: { error in
      let reason = (error as? MountControlError)?.description ?? ""
      return reason.contains("chiusura di Google Drive non riuscita dopo 2 tentativi")
        && reason.contains("User canceled. (-128)")
        && reason.contains("Google Drive riaperto, radice leggibile")
    }
    let state = fake.snapshot
    #expect(state.quits == 1)
    #expect(state.terminates == 1)
    #expect(state.opens == 1, "open -a invocato prima di propagare l'errore")
    #expect(state.rootReads >= 1, "attesa della radice tentata")
    #expect(between == 0, "nessuna fase a Drive chiuso")
  }

  @Test("riapertura fallita con il processo assente: open -a ripetuto prima dell'errore")
  func failedReopenIsRetriedBeforeThrowing() {
    let fake = FakeDrive()
    fake.failingOpens = 1
    #expect {
      try MountControl.cycleDrive(Self.config, drive: fake.control())
    } throws: { error in
      let reason = (error as? MountControlError)?.description ?? ""
      return reason.hasPrefix("riapertura di Google Drive")
        && reason.contains("Google Drive riaperto, radice leggibile")
    }
    let state = fake.snapshot
    #expect(state.opens == 2)
    #expect(state.running)
  }

  // MARK: - Caricamenti

  @Test("i caricamenti in corso si attendono prima della chiusura, fuori dalla misura")
  func pendingUploadsAreAwaited() throws {
    let fake = FakeDrive()
    fake.pendingUploadReads = 2
    let phases = try MountControl.cycleDrive(Self.config, drive: fake.control())
    let state = fake.snapshot
    #expect(phases.uploadWaitTimedOut == false)
    #expect(state.uploadReads == 3)
    #expect(state.pauses == [2, 2])
    #expect(phases.quitMethod == .osascript)
  }

  @Test("l'attesa dei caricamenti scaduta: la chiusura procede e il ciclo lo annota")
  func uploadWaitTimeoutIsNoted() throws {
    let fake = FakeDrive()
    fake.pendingUploadReads = nil
    let phases = try MountControl.cycleDrive(
      Self.config, drive: fake.control(uploadWaitTimeout: 0))
    let state = fake.snapshot
    #expect(phases.uploadWaitTimedOut == true)
    #expect(state.quits == 1)
    #expect(state.opens == 1)
    let result = CycleResult(
      unmountMs: phases.unmountMs, remountMs: phases.remountMs,
      facts: VolumeFacts(volumeClass: "sync-gdrive", root: Self.config.root), testOnly: false,
      unmountAttempts: phases.unmountAttempts, quitMethod: phases.quitMethod,
      uploadWaitTimedOut: phases.uploadWaitTimedOut)
    #expect(result.driveQuitNote == "chiusura=osascript attesaCaricamenti=scaduta")
  }

  @Test("le altre classi non hanno la nota di chiusura di Drive")
  func noDriveNoteForOtherClasses() {
    let result = CycleResult(
      unmountMs: 1, remountMs: 1, facts: VolumeFacts(volumeClass: "external-apfs", root: "/x"),
      testOnly: false, unmountAttempts: 2)
    #expect(result.driveQuitNote == nil)
  }

  // MARK: - Precondizione della guardia

  /// Una directory temporanea leggibile, fuori da `~/Library/CloudStorage`.
  private static func temporaryRoot() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appending(
      path: "spike02-drive-\(UUID().uuidString)/iMAGE-Surfer-Spike02", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  @Test("sync-gdrive con il servizio spento è rifiutata con il motivo del servizio")
  func driveNotRunningIsRefused() throws {
    let root = try Self.temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
    let config = ClassConfig(volumeClass: .syncGDrive, root: root.fileSystemPath)

    let (_, refused) = VolumeGuard.verify(config, driveRunning: { false })
    #expect(refused == .refused("servizio Google Drive non in esecuzione"))
    #expect(refused == .refused(DriveControl.notRunningReason))

    // Con il servizio attivo si applica la regola della forma della radice.
    let (_, shape) = VolumeGuard.verify(config, driveRunning: { true })
    guard case .refused(let reason) = shape else {
      Issue.record("atteso un rifiuto per la forma, ottenuto \(shape)")
      return
    }
    #expect(reason.contains("non ha la forma"))
  }

  @Test("la precondizione del servizio non si consulta per le altre classi")
  func otherClassesIgnoreDriveService() throws {
    let root = try Self.temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
    var consulted = false
    let config = ClassConfig(volumeClass: .externalAPFS, root: root.fileSystemPath)
    let (_, outcome) = VolumeGuard.verify(
      config, allowVirtual: true,
      driveRunning: {
        consulted = true
        return false
      })
    #expect(!consulted)
    #expect(outcome != .refused(DriveControl.notRunningReason))
  }

  @Test("il ciclo di sync-gdrive con il servizio spento si ferma alla guardia, senza chiudere")
  func cycleRefusesWhenDriveNotRunning() throws {
    let root = try Self.temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
    let fake = FakeDrive()
    let stopped = fake.control()
    let drive = DriveControl(
      quit: stopped.quit, terminate: stopped.terminate, isRunning: { false }, open: stopped.open,
      isRootReadable: stopped.isRootReadable, hasPendingUploads: stopped.hasPendingUploads,
      pause: stopped.pause)
    let config = VolumeConfig(classes: [
      ClassConfig(volumeClass: .syncGDrive, root: root.fileSystemPath)
    ])
    #expect(
      throws: MountControlError.failed(
        "guardia prima dello smontaggio: servizio Google Drive non in esecuzione")
    ) {
      try MountControl.cycle(for: .syncGDrive, config: config, drive: drive)
    }
    let state = fake.snapshot
    #expect(state.quits == 0)
    #expect(state.terminates == 0)
  }

  // MARK: - Radice non leggibile

  @Test("il motivo di una radice non leggibile distingue il permesso negato dall'assenza")
  func rootRefusalReasonClassifiesErrno() {
    let root = "/Volumes/spike02-smb/iMAGE-Surfer-Spike02"
    #expect(
      VolumeGuard.rootRefusalReason(root: root, errno: EPERM)
        == "radice non accessibile (permesso negato da macOS): \(root)")
    #expect(
      VolumeGuard.rootRefusalReason(root: root, errno: EACCES)
        == "radice non accessibile (permesso negato da macOS): \(root)")
    #expect(VolumeGuard.rootRefusalReason(root: root, errno: ENOENT) == "radice assente: \(root)")
    #expect(
      VolumeGuard.rootRefusalReason(root: root, errno: ENOTDIR)
        == "radice non è una cartella: \(root)")
    #expect(
      VolumeGuard.rootRefusalReason(root: root, errno: EIO)
        == "radice non leggibile (\(String(cString: strerror(EIO)))): \(root)")
    #expect(
      VolumeGuard.rootRefusalReason(root: root, errno: nil) == "radice non leggibile: \(root)")
  }

  @Test("l'errno dell'accesso alla radice: assente, file, directory, directory senza permessi")
  func rootAccessErrnoReadsTheFileSystem() throws {
    let root = try Self.temporaryRoot()
    let base = root.deletingLastPathComponent()
    defer { try? FileManager.default.removeItem(at: base) }
    #expect(VolumeInspector.rootAccessErrno(root.fileSystemPath) == nil)
    #expect(
      VolumeInspector.rootAccessErrno(base.appending(path: "assente").fileSystemPath) == ENOENT)
    let file = base.appending(path: "file.txt", directoryHint: .notDirectory)
    try Data("x\n".utf8).write(to: file)
    #expect(VolumeInspector.rootAccessErrno(file.fileSystemPath) == ENOTDIR)

    let locked = base.appending(path: "chiusa", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: false)
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
    }
    if geteuid() != 0 {
      #expect(VolumeInspector.rootAccessErrno(locked.fileSystemPath) == EACCES)
      let config = ClassConfig(volumeClass: .externalAPFS, root: locked.fileSystemPath)
      let (inspection, outcome) = VolumeGuard.verify(config, allowVirtual: true)
      #expect(!inspection.rootPresent)
      #expect(inspection.rootErrno == EACCES)
      #expect(
        outcome
          == .refused("radice non accessibile (permesso negato da macOS): \(config.root)"))
    }
  }
}
