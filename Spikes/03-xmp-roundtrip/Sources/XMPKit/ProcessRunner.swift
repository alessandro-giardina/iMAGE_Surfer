import Darwin
import Foundation

// Esecuzione di processi figli con scadenza e cattura dell'uscita.
//
// Copiato da `Spikes/02-fsevents-identity/Sources/ProbeKit/ProcessRunner.swift`, non importato, e
// adattato a questo banco:
//
// - niente variabili d'ambiente trattenute: il banco n°3 non ha segreti da proteggere, e il figlio
//   eredita l'ambiente del processo corrente;
// - in più `RunningProcess`, un figlio avviato e non ancora atteso, il cui stdout si legge riga per
//   riga mentre gira: serve a lanciare lo scrittore simulato, attenderne `PRONTO`, fare altro e
//   solo dopo raccoglierne il rapporto. `ProcessRunner.run` è `RunningProcess.launch` più `wait`.

/// L'esito di un processo eseguito da `ProcessRunner` o atteso da `RunningProcess`.
public struct ProcessResult: Sendable, Equatable {
  /// Lo stato d'uscita, oppure il numero del segnale se il processo è terminato per un segnale.
  public var status: Int32
  /// Vero se il processo è uscito normalmente e non per un segnale.
  public var exitedNormally: Bool
  /// Vero se la scadenza è passata e il processo è stato terminato.
  public var timedOut: Bool
  public var stdout: String
  public var stderr: String

  /// Vero se il processo è uscito da solo con stato 0.
  public var succeeded: Bool { exitedNormally && status == 0 && !timedOut }
}

/// Errori di `ProcessRunner`: ciascuno nomina il comando.
public enum ProcessRunnerError: Error, Equatable, CustomStringConvertible, LocalizedError {
  /// Il comando non è partito.
  case launchFailed(command: [String], reason: String)
  /// Il comando è uscito con stato diverso da 0, per un segnale, o per la scadenza.
  case failed(command: [String], result: ProcessResult)

  public var description: String {
    switch self {
    case .launchFailed(let command, let reason):
      "avvio fallito: \(command.joined(separator: " ")): \(reason)"
    case .failed(let command, let result):
      (result.timedOut
        ? "scadenza superata: \(command.joined(separator: " "))"
        : "comando fallito con stato \(result.status): \(command.joined(separator: " "))")
        + "\nstdout: \(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines))"
        + "\nstderr: \(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))"
    }
  }

  public var errorDescription: String? { description }
}

/// Esecuzione sincrona di un comando esterno, con scadenza.
public enum ProcessRunner {
  /// Attesa massima, dopo la scadenza o dopo l'uscita, per la terminazione e per la chiusura delle
  /// pipe (un nipote può tenerle aperte).
  static let drainTimeout: TimeInterval = 5

  /// Esegue `executable` con `arguments` e attende la sua uscita, al più `timeout` secondi.
  ///
  /// Vedi `RunningProcess.launch` e `RunningProcess.wait(timeout:)`.
  public static func run(
    _ executable: String, _ arguments: [String], timeout: TimeInterval = 60
  ) throws -> ProcessResult {
    try RunningProcess.launch(executable, arguments).wait(timeout: timeout)
  }

  /// Come `run`, ma un esito diverso da «uscito con 0» diventa `ProcessRunnerError.failed`.
  ///
  /// - Returns: lo stdout del comando.
  @discardableResult
  public static func runChecked(
    _ executable: String, _ arguments: [String], timeout: TimeInterval = 60
  ) throws -> String {
    let result = try run(executable, arguments, timeout: timeout)
    guard result.succeeded else {
      throw ProcessRunnerError.failed(command: [executable] + arguments, result: result)
    }
    return result.stdout
  }
}

/// Un processo figlio avviato e non ancora atteso.
///
/// Stdout e stderr vanno su due pipe, lette in continuazione da due thread mentre il figlio gira,
/// così che nessuna delle due possa riempirsi e bloccarlo; lo stdout letto finora è consultabile
/// con `waitForLine(_:timeout:)`. Il figlio eredita l'ambiente del processo corrente e ha lo stdin
/// chiuso. Un `RunningProcess` si attende una volta sola con `wait(timeout:)`.
public final class RunningProcess: @unchecked Sendable {
  /// Il comando, per i messaggi d'errore.
  public let command: [String]
  /// Il pid del figlio.
  public let pid: Int32

  private let process: Process
  private let exited: DispatchSemaphore
  private let readers: DispatchGroup
  private let output: StreamBuffer
  private let errors: StreamBuffer

  private init(
    command: [String], process: Process, exited: DispatchSemaphore, readers: DispatchGroup,
    output: StreamBuffer, errors: StreamBuffer
  ) {
    self.command = command
    self.pid = process.processIdentifier
    self.process = process
    self.exited = exited
    self.readers = readers
    self.output = output
    self.errors = errors
  }

  /// Avvia `executable` con `arguments` senza attenderlo.
  ///
  /// - Throws: `ProcessRunnerError.launchFailed` se il comando non parte.
  public static func launch(_ executable: String, _ arguments: [String]) throws -> RunningProcess {
    let command = [executable] + arguments
    let process = Process()
    process.executableURL = URL(filePath: executable)
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    let outPipe = Pipe()
    let errPipe = Pipe()
    process.standardOutput = outPipe
    process.standardError = errPipe
    let exited = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in exited.signal() }
    do {
      try process.run()
    } catch {
      throw ProcessRunnerError.launchFailed(command: command, reason: error.localizedDescription)
    }

    let output = StreamBuffer()
    let errors = StreamBuffer()
    let readers = DispatchGroup()
    for (handle, buffer) in [
      (outPipe.fileHandleForReading, output), (errPipe.fileHandleForReading, errors),
    ] {
      readers.enter()
      DispatchQueue.global().async {
        while true {
          let chunk = handle.availableData
          if chunk.isEmpty { break }
          buffer.append(chunk)
        }
        buffer.finish()
        readers.leave()
      }
    }
    return RunningProcess(
      command: command, process: process, exited: exited, readers: readers, output: output,
      errors: errors)
  }

  /// Attende che lo stdout contenga una riga uguale a `line`, al più `timeout` secondi.
  ///
  /// - Returns: vero se la riga è arrivata; falso se la scadenza è passata o lo stdout si è chiuso
  ///   prima, per esempio perché il figlio è uscito.
  public func waitForLine(_ line: String, timeout: TimeInterval) -> Bool {
    output.waitUntil(deadline: Date(timeIntervalSinceNow: timeout)) { data in
      String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
        .dropLast().contains { $0 == line }
    }
  }

  /// Attende l'uscita del figlio, al più `timeout` secondi, e ne restituisce l'esito.
  ///
  /// Alla scadenza il figlio riceve `terminate()` (e `SIGKILL` se non esce entro
  /// `ProcessRunner.drainTimeout`), e l'esito porta `timedOut == true`.
  public func wait(timeout: TimeInterval) -> ProcessResult {
    var timedOut = false
    if exited.wait(timeout: .now() + timeout) == .timedOut {
      timedOut = true
      process.terminate()
      if exited.wait(timeout: .now() + ProcessRunner.drainTimeout) == .timedOut {
        kill(process.processIdentifier, SIGKILL)
        _ = exited.wait(timeout: .now() + ProcessRunner.drainTimeout)
      }
    }
    _ = readers.wait(timeout: .now() + ProcessRunner.drainTimeout)

    return ProcessResult(
      status: process.isRunning ? -1 : process.terminationStatus,
      exitedNormally: !process.isRunning && process.terminationReason == .exit,
      timedOut: timedOut,
      stdout: String(decoding: output.snapshot(), as: UTF8.self),
      stderr: String(decoding: errors.snapshot(), as: UTF8.self))
  }
}

/// I byte di una pipe, accumulati da un thread di lettura e consultati dal chiamante, sotto
/// `NSCondition`.
private final class StreamBuffer: @unchecked Sendable {
  private let condition = NSCondition()
  private var data = Data()
  private var finished = false

  func append(_ chunk: Data) {
    condition.lock()
    defer { condition.unlock() }
    data.append(chunk)
    condition.broadcast()
  }

  /// La pipe si è chiusa: non arriveranno altri byte.
  func finish() {
    condition.lock()
    defer { condition.unlock() }
    finished = true
    condition.broadcast()
  }

  func snapshot() -> Data {
    condition.lock()
    defer { condition.unlock() }
    return data
  }

  /// Attende che `predicate` sia vero sui byte accumulati, fino a `deadline` o alla chiusura.
  func waitUntil(deadline: Date, _ predicate: (Data) -> Bool) -> Bool {
    condition.lock()
    defer { condition.unlock() }
    while true {
      if predicate(data) { return true }
      if finished || !condition.wait(until: deadline) { return predicate(data) }
    }
  }
}
