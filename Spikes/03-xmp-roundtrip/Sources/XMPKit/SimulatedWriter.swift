import Darwin
import Foundation

// Lo scrittore simulato del cancello n°3 (AC-2), eseguito dal processo separato `xmpwriter`.
//
// È uno scrittore **generico**: non imita alcuno strumento reale, né per nome né per contenuto né
// per comportamento. Sostituisce un sidecar con un temporaneo nella stessa cartella più
// `rename(2)`, mai sul posto, in una di due modalità:
//
// - `coordinata`: lettura, trattenuta e scrittura dentro **un solo**
//   `NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt:options: .forReplacing)`;
// - `non-coordinata`: gli stessi passi, senza coordinatore.
//
// La lettura precede la trattenuta: un processo trattenuto rappresenta uno scrittore lento che ha
// letto presto, e che poi sostituisce il file con ciò che aveva letto. Il contenuto è `conserva`
// (rilegge il sidecar e aggiunge `simw:Mark` con il serializzatore di `XMPKit`) oppure `cieco`
// (un pacchetto fisso, senza leggere nulla). Il rapporto è un `WriterReport`.

/// La modalità dello scrittore simulato.
public enum WriterMode: String, CaseIterable, Sendable {
  /// Lettura e scrittura dentro un solo blocco coordinato.
  case coordinata
  /// Nessun coordinatore: il coordinamento di sistema è ignorato deliberatamente.
  case nonCoordinata = "non-coordinata"
}

/// Il contenuto che lo scrittore simulato scrive.
public enum WriterContent: String, CaseIterable, Sendable {
  /// Rilegge il sidecar, imposta `simw:Mark` e conserva tutto il resto.
  case conserva
  /// Un pacchetto fisso con `xmp:Rating="5"`, `xmp:Label="Green"` e `simw:Mark`, senza leggere.
  case cieco
}

/// Un errore dello scrittore simulato: nessuna scrittura è avvenuta.
public enum SimulatedWriterError: Error, Equatable, Sendable, CustomStringConvertible {
  /// Contenuto `conserva` su un sidecar che non si analizza: niente scrittura (stato 4).
  case malformed(reason: String)
  /// Il coordinatore ha riferito un errore (stato 1).
  case coordination(String)
  /// Una chiamata di sistema è fallita (stato 1).
  case system(action: String, code: Int32)
  /// Lo stdout di `xmpwriter` non contiene una riga JSON di `WriterReport`.
  case missingReport(stdout: String)

  public var description: String {
    switch self {
    case .malformed(let reason):
      "sidecar malformato, nessuna scrittura: \(reason)"
    case .coordination(let message):
      "coordinamento fallito: \(message)"
    case .system(let action, let code):
      "\(action) fallita: \(String(cString: strerror(code))) (errno \(code))"
    case .missingReport(let stdout):
      "nessun rapporto JSON nello stdout di xmpwriter: \(stdout)"
    }
  }

  /// Lo stato d'uscita di `xmpwriter` per questo errore.
  public var exitStatus: Int32 {
    if case .malformed = self { return SimulatedWriter.malformedStatus }
    return SimulatedWriter.failureStatus
  }
}

/// Lo scrittore simulato: `run` è ciò che esegue `xmpwriter`; `arguments`, `launch` e `report`
/// sono ciò che usa chi lo avvia come processo separato.
public enum SimulatedWriter {
  /// La riga che `xmpwriter` stampa, e svuota, subito prima di chiedere il coordinamento o di
  /// scrivere.
  public static let readyLine = "PRONTO"
  /// Stato d'uscita per un uso errato.
  public static let usageStatus: Int32 = 2
  /// Stato d'uscita per un sidecar `conserva` malformato, senza scrittura.
  public static let malformedStatus: Int32 = 4
  /// Stato d'uscita per un errore di sistema o del coordinatore.
  public static let failureStatus: Int32 = 1
  /// Il nome del campo del marchio, nel namespace `XMPNamespace.simw`.
  public static let markProperty = "Mark"
  /// Il rating del contenuto `cieco`.
  public static let blindRating = 5
  /// L'etichetta del contenuto `cieco`.
  public static let blindLabel = "Green"

  /// Il temporaneo dello scrittore simulato per `target`: `.<nome>.simw-<pid>`, nella stessa
  /// cartella.
  public static func temporaryURL(for target: URL, pid: Int32 = getpid()) -> URL {
    target.deletingLastPathComponent()
      .appending(path: ".\(target.lastPathComponent).simw-\(pid)", directoryHint: .notDirectory)
  }

  // MARK: Esecuzione

  /// Sostituisce `target` una volta e riferisce gli istanti.
  ///
  /// Registra `startedAt`, chiama `ready` (in `xmpwriter` stampa `PRONTO` e svuota lo stdout) e
  /// registra `readyAt`. Poi, dentro il blocco coordinato in modalità `coordinata` o senza in
  /// modalità `non-coordinata`: registra `enteredAt` (solo `coordinata`), legge il sidecar (solo
  /// `conserva`), attende `holdMs` millisecondi, imposta il marchio, scrive il temporaneo con
  /// `fsync`, lo rinomina sul bersaglio e registra `wroteAt`.
  ///
  /// Con `conserva` un sidecar assente nasce dal modello minimo senza rating
  /// (`XMPPacket.minimal(rating: nil)`), come per il banco.
  ///
  /// - Throws: `SimulatedWriterError.malformed` se il contenuto è `conserva` e il sidecar non si
  ///   analizza; `.coordination` o `.system` per un errore del coordinatore o di sistema. In ogni
  ///   caso il bersaglio non è stato sostituito.
  public static func run(
    target: URL, mode: WriterMode, content: WriterContent, mark: String, holdMs: Int,
    ready: () -> Void
  ) throws(SimulatedWriterError) -> WriterReport {
    let startedAt = Date().timeIntervalSince1970
    ready()
    let readyAt = Date().timeIntervalSince1970
    var enteredAt: Double?
    var outcome: Result<(wroteAt: Double, digest: String), SimulatedWriterError>

    switch mode {
    case .coordinata:
      var coordinationError: NSError?
      outcome = .failure(.coordination("il blocco coordinato non è stato eseguito"))
      NSFileCoordinator(filePresenter: nil).coordinate(
        writingItemAt: target, options: .forReplacing, error: &coordinationError
      ) { _ in
        enteredAt = Date().timeIntervalSince1970
        outcome = readHoldWrite(target: target, content: content, mark: mark, holdMs: holdMs)
      }
      if let coordinationError {
        throw .coordination("\(coordinationError.localizedDescription) (\(coordinationError.code))")
      }
    case .nonCoordinata:
      outcome = readHoldWrite(target: target, content: content, mark: mark, holdMs: holdMs)
    }

    let written = try outcome.get()
    return WriterReport(
      mode: mode.rawValue, content: content.rawValue, mark: mark, pid: getpid(),
      startedAt: startedAt, readyAt: readyAt, enteredAt: enteredAt, wroteAt: written.wroteAt,
      writtenSha256: written.digest)
  }

  /// Lettura (solo `conserva`), trattenuta, modifica e sostituzione con temporaneo più `rename(2)`.
  private static func readHoldWrite(
    target: URL, content: WriterContent, mark: String, holdMs: Int
  ) -> Result<(wroteAt: Double, digest: String), SimulatedWriterError> {
    var packet: XMPPacket
    switch content {
    case .conserva:
      let existing: Data?
      switch read(target) {
      case .success(let data): existing = data
      case .failure(let error): return .failure(error)
      }
      if let existing {
        do {
          packet = try XMPPacket(data: existing)
        } catch {
          return .failure(.malformed(reason: error.reason))
        }
      } else {
        packet = XMPPacket.minimal(rating: nil)
      }
    case .cieco:
      packet = XMPPacket.minimal(rating: blindRating)
      packet.set("Label", namespace: XMPNamespace.xmp, value: blindLabel)
    }

    if holdMs > 0 {
      Thread.sleep(forTimeInterval: Double(holdMs) / 1000)
    }

    packet.set(markProperty, namespace: XMPNamespace.simw, value: mark)
    let bytes = packet.serialized()
    let temporary = temporaryURL(for: target)
    if let failure = writeNewFile(temporary.fileSystemPath, bytes) {
      unlink(temporary.fileSystemPath)
      return .failure(failure)
    }
    guard rename(temporary.fileSystemPath, target.fileSystemPath) == 0 else {
      let failure = systemError(
        "rename di \(temporary.lastPathComponent) su \(target.fileSystemPath)")
      unlink(temporary.fileSystemPath)
      return .failure(failure)
    }
    return .success((Date().timeIntervalSince1970, Fixtures.sha256Hex(of: bytes)))
  }

  // MARK: Avvio come processo separato

  /// Gli argomenti di `xmpwriter` per una sostituzione di `target`.
  public static func arguments(
    target: URL, mode: WriterMode, content: WriterContent, mark: String, holdMs: Int = 0
  ) -> [String] {
    [
      "--target", target.fileSystemPath, "--mode", mode.rawValue, "--content", content.rawValue,
      "--mark", mark, "--hold-ms", String(holdMs),
    ]
  }

  /// Avvia `xmpwriter` come processo separato, senza attenderlo: il chiamante attende
  /// `readyLine` con `RunningProcess.waitForLine(_:timeout:)`, poi l'uscita con
  /// `RunningProcess.wait(timeout:)`, e legge il rapporto con `report(fromStdout:)`.
  ///
  /// - Parameter executable: predefinito `XMPPaths.xmpwriterExecutable`.
  public static func launch(
    executable: URL = XMPPaths.xmpwriterExecutable, target: URL, mode: WriterMode,
    content: WriterContent, mark: String, holdMs: Int = 0
  ) throws -> RunningProcess {
    try RunningProcess.launch(
      executable.fileSystemPath,
      arguments(target: target, mode: mode, content: content, mark: mark, holdMs: holdMs))
  }

  /// La riga JSON di uscita di `xmpwriter`, codificata come `report(fromStdout:)` la rilegge:
  /// chiavi ordinate, una sola riga, barre non sostituite.
  public static func reportLine(_ report: WriterReport) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(report), as: UTF8.self)
  }

  /// Il `WriterReport` dall'ultima riga che inizia con `{` dello stdout di `xmpwriter`.
  ///
  /// - Throws: `SimulatedWriterError.missingReport` se non c'è una tale riga; l'errore di
  ///   `JSONDecoder` se la riga non è un `WriterReport`.
  public static func report(fromStdout stdout: String) throws -> WriterReport {
    guard
      let line = stdout.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("{") })
    else {
      throw SimulatedWriterError.missingReport(stdout: stdout)
    }
    return try JSONDecoder().decode(WriterReport.self, from: Data(line.utf8))
  }

  // MARK: File system

  /// I byte di `url`, `nil` se non esiste.
  private static func read(_ url: URL) -> Result<Data?, SimulatedWriterError> {
    let path = url.fileSystemPath
    let descriptor = open(path, O_RDONLY)
    guard descriptor >= 0 else {
      if errno == ENOENT { return .success(nil) }
      return .failure(systemError("apertura in lettura di \(path)"))
    }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    do {
      return .success(try handle.readToEnd() ?? Data())
    } catch {
      return .failure(.system(action: "lettura di \(path)", code: EIO))
    }
  }

  /// Crea `path` con `O_EXCL`, vi scrive `data`, esegue `fsync` e lo chiude; l'errore, se c'è.
  private static func writeNewFile(_ path: String, _ data: Data) -> SimulatedWriterError? {
    let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
    guard descriptor >= 0 else { return systemError("creazione esclusiva di \(path)") }
    defer { close(descriptor) }
    let failure: SimulatedWriterError? = data.withUnsafeBytes { buffer in
      var offset = 0
      while offset < buffer.count {
        let written = Darwin.write(descriptor, buffer.baseAddress! + offset, buffer.count - offset)
        guard written >= 0 else {
          if errno == EINTR { continue }
          return systemError("scrittura di \(path)")
        }
        offset += written
      }
      return nil
    }
    if let failure { return failure }
    guard fsync(descriptor) == 0 else { return systemError("fsync di \(path)") }
    return nil
  }

  /// L'errore di sistema di `action`, con l'`errno` corrente. `errno` si legge prima di costruire
  /// il messaggio, che potrebbe cambiarlo.
  private static func systemError(_ action: @autoclosure () -> String) -> SimulatedWriterError {
    let code = errno
    return .system(action: action(), code: code)
  }
}
