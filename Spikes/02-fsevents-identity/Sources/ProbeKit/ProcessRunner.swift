import Darwin
import Foundation

/// L'esito di un processo eseguito da `ProcessRunner`.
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
  /// Le variabili d'ambiente del banco che non passano ai processi figli: la password SMB.
  static let withheldVariables: Set<String> = [SMBMount.passwordVariable]

  /// L'ambiente di un processo figlio: quello di `parent` senza `withheldVariables`.
  static func childEnvironment(
    _ parent: [String: String] = ProcessInfo.processInfo.environment
  ) -> [String: String] {
    parent.filter { !withheldVariables.contains($0.key) }
  }

  /// Esegue `executable` con `arguments` e attende la sua uscita, al più `timeout` secondi.
  ///
  /// Stdout e stderr vanno su due pipe, lette in parallelo mentre si attende, così che nessuna
  /// delle due possa riempirsi e bloccare il comando. L'attesa è un `DispatchSemaphore` segnalato
  /// dal `terminationHandler`; alla scadenza il processo riceve `terminate()` (e `SIGKILL` se non
  /// esce entro `drainTimeout`), e l'esito porta `timedOut == true`. Il comando eredita l'ambiente
  /// del banco senza `withheldVariables` (`childEnvironment`).
  public static func run(
    _ executable: String, _ arguments: [String], timeout: TimeInterval = 60
  ) throws -> ProcessResult {
    let process = Process()
    process.executableURL = URL(filePath: executable)
    process.arguments = arguments
    process.environment = childEnvironment()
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
      throw ProcessRunnerError.launchFailed(
        command: [executable] + arguments, reason: error.localizedDescription)
    }

    let outBuffer = LockedData()
    let errBuffer = LockedData()
    let readers = DispatchGroup()
    for (handle, buffer) in [
      (outPipe.fileHandleForReading, outBuffer), (errPipe.fileHandleForReading, errBuffer),
    ] {
      readers.enter()
      DispatchQueue.global().async {
        buffer.set(handle.readDataToEndOfFile())
        readers.leave()
      }
    }

    var timedOut = false
    if exited.wait(timeout: .now() + timeout) == .timedOut {
      timedOut = true
      process.terminate()
      if exited.wait(timeout: .now() + drainTimeout) == .timedOut {
        kill(process.processIdentifier, SIGKILL)
        _ = exited.wait(timeout: .now() + drainTimeout)
      }
    }
    _ = readers.wait(timeout: .now() + drainTimeout)

    return ProcessResult(
      status: process.isRunning ? -1 : process.terminationStatus,
      exitedNormally: !process.isRunning && process.terminationReason == .exit,
      timedOut: timedOut,
      stdout: String(decoding: outBuffer.get(), as: UTF8.self),
      stderr: String(decoding: errBuffer.get(), as: UTF8.self))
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

/// Un buffer scritto da un thread di lettura e letto dal chiamante, sotto `NSLock`.
private final class LockedData: @unchecked Sendable {
  private let lock = NSLock()
  private var data = Data()

  func set(_ value: Data) {
    lock.lock()
    defer { lock.unlock() }
    data = value
  }

  func get() -> Data {
    lock.lock()
    defer { lock.unlock() }
    return data
  }
}
