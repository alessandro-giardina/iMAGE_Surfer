import Foundation

/// I comandi con cui il banco chiude, osserva e riapre il servizio «Google Drive»: il ciclo di
/// `sync-gdrive` e la precondizione della sua guardia passano di qui, così che i test possano
/// sostituirli e riprodurre i guasti dell'app senza toccarla.
///
/// Con caricamenti in corso Drive risponde a `quit` con un dialogo di conferma e `osascript` esce
/// subito con `User canceled. (-128)`: l'app si chiuderebbe solo al clic di una persona. Il ciclo
/// quindi attende prima la fine dei caricamenti, e se la chiusura non avviene ripiega su `SIGTERM`,
/// che non apre dialoghi.
public struct DriveControl: Sendable {
  /// Il metodo con cui il processo è uscito.
  public enum QuitMethod: String, Sendable, Equatable {
    /// `osascript -e 'quit app "Google Drive"'`, con l'uscita entro `quitGrace`.
    case osascript
    /// `pkill -TERM -x "Google Drive"`, dopo una chiusura con `osascript` rifiutata o non avvenuta.
    case sigterm
  }

  /// Chiede all'app di chiudersi (`osascript -e 'quit app "Google Drive"'`). Lancia se l'app
  /// rifiuta o rimanda la chiusura (`User canceled. (-128)` con il dialogo di conferma aperto).
  public var quit: @Sendable () throws -> Void
  /// Invia `SIGTERM` al processo (`pkill -TERM -x "Google Drive"`); nessun processo trovato non è
  /// un errore.
  public var terminate: @Sendable () throws -> Void
  /// Vero se il processo «Google Drive» è in esecuzione (`pgrep -x "Google Drive"` con stato 0).
  public var isRunning: @Sendable () -> Bool
  /// Riapre l'app (`open -a "Google Drive"`).
  public var open: @Sendable () throws -> Void
  /// Vero se la radice è una directory leggibile.
  public var isRootReadable: @Sendable (String) -> Bool
  /// Vero se sotto la radice c'è almeno un elemento non ancora caricato o in caricamento.
  public var hasPendingUploads: @Sendable (String) -> Bool
  /// La pausa fra due letture dei caricamenti.
  public var pause: @Sendable (TimeInterval) -> Void
  /// Attesa massima della fine dei caricamenti prima della chiusura; alla scadenza si chiude
  /// comunque, e il ciclo lo annota.
  public var uploadWaitTimeout: TimeInterval
  /// Intervallo fra due letture dei caricamenti.
  public var uploadPollInterval: TimeInterval
  /// Attesa dell'uscita del processo dopo `osascript`, prima del ripiego su `SIGTERM`.
  public var quitGrace: TimeInterval
  /// Attesa massima dell'uscita del processo dopo `SIGTERM`.
  public var quitTimeout: TimeInterval
  /// Attesa massima della radice leggibile dopo la riapertura.
  public var reopenTimeout: TimeInterval

  public init(
    quit: @escaping @Sendable () throws -> Void,
    terminate: @escaping @Sendable () throws -> Void,
    isRunning: @escaping @Sendable () -> Bool,
    open: @escaping @Sendable () throws -> Void,
    isRootReadable: @escaping @Sendable (String) -> Bool = VolumeInspector.isReadableDirectory,
    hasPendingUploads: @escaping @Sendable (String) -> Bool = {
      DriveControl.anyPendingUpload(under: $0)
    },
    pause: @escaping @Sendable (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
    uploadWaitTimeout: TimeInterval = 120, uploadPollInterval: TimeInterval = 2,
    quitGrace: TimeInterval = 5, quitTimeout: TimeInterval = 30,
    reopenTimeout: TimeInterval = 120
  ) {
    self.quit = quit
    self.terminate = terminate
    self.isRunning = isRunning
    self.open = open
    self.isRootReadable = isRootReadable
    self.hasPendingUploads = hasPendingUploads
    self.pause = pause
    self.uploadWaitTimeout = uploadWaitTimeout
    self.uploadPollInterval = uploadPollInterval
    self.quitGrace = quitGrace
    self.quitTimeout = quitTimeout
    self.reopenTimeout = reopenTimeout
  }

  /// Il nome dell'app e del processo.
  public static let appName = "Google Drive"
  /// Il motivo del rifiuto della guardia di `sync-gdrive` quando il servizio non è in esecuzione.
  public static let notRunningReason = "servizio \(appName) non in esecuzione"

  /// I comandi reali: `osascript`, `pkill -TERM`, `pgrep`, `open`.
  public static let live = DriveControl(
    quit: {
      try MountControl.command("/usr/bin/osascript", ["-e", "quit app \"\(appName)\""])
    },
    terminate: {
      // `pkill` esce con 1 se nessun processo corrisponde: il processo è già uscito.
      let command = ["/usr/bin/pkill", "-TERM", "-x", appName]
      let result: ProcessResult
      do {
        result = try ProcessRunner.run(command[0], Array(command.dropFirst()), timeout: 10)
      } catch {
        throw MountControlError.failed(error.localizedDescription)
      }
      guard result.exitedNormally, !result.timedOut, result.status == 0 || result.status == 1
      else {
        throw MountControlError.failed(
          ProcessRunnerError.failed(command: command, result: result).description)
      }
    },
    isRunning: {
      let result = try? ProcessRunner.run("/usr/bin/pgrep", ["-x", appName], timeout: 10)
      return result?.succeeded == true
    },
    open: { try MountControl.command("/usr/bin/open", ["-a", appName]) })

  /// Vero se un elemento sotto `root` (compresa la radice) risulta non caricato
  /// (`ubiquitousItemIsUploadedKey == false`) o in caricamento
  /// (`ubiquitousItemIsUploadingKey == true`). Un elemento che non risponde alle chiavi non conta.
  public static func anyPendingUpload(under root: String) -> Bool {
    let keys: Set<URLResourceKey> = [.ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey]
    func pending(_ url: URL) -> Bool {
      var fresh = url
      fresh.removeAllCachedResourceValues()
      guard let values = try? fresh.resourceValues(forKeys: keys) else { return false }
      return values.ubiquitousItemIsUploaded == false || values.ubiquitousItemIsUploading == true
    }
    let rootURL = URL(filePath: root, directoryHint: .isDirectory)
    if pending(rootURL) { return true }
    guard
      let items = FileManager.default.enumerator(
        at: rootURL, includingPropertiesForKeys: Array(keys), options: [],
        errorHandler: { _, _ in true })
    else { return false }
    for case let url as URL in items where pending(url) { return true }
    return false
  }
}
