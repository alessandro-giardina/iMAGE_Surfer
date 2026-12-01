import Darwin
import Foundation

/// Errori di un'operazione «di un'altra applicazione».
public enum ExternalOpError: Error, Equatable, CustomStringConvertible, LocalizedError {
  /// Operazione sconosciuta o numero di argomenti sbagliato.
  case usage(String)
  /// L'operazione è fallita nel processo che la esegue.
  case failed(String)
  /// Il processo figlio non è uscito con 0.
  case childFailed(command: [String], status: Int32, stderr: String)

  public var description: String {
    switch self {
    case .usage(let message): message
    case .failed(let message): message
    case .childFailed(let command, let status, let stderr):
      "external-op fallita con stato \(status): \(command.joined(separator: " ")): "
        + stderr.trimmingCharacters(in: .whitespacesAndNewlines)
    }
  }

  public var errorDescription: String? { description }
}

/// Le operazioni che un **processo figlio reale**, `fsbench external-op <op> <argomenti>`, esegue
/// al posto di un'altra applicazione nelle prove della matrice di FR-054.
public enum ExternalOp: String, Sendable, Equatable, CaseIterable {
  /// `rename <src> <dst>`: `rename(2)` nella stessa cartella.
  case rename
  /// `move <src> <dst>`: `rename(2)` in un'altra cartella dello stesso volume.
  case move
  /// `copy <src> <dst>`: `copyfile` con `COPYFILE_ALL`.
  case copy
  /// `safe-save-cocoa <path>`: nuovi byte in un temporaneo della stessa cartella, poi
  /// `FileManager.replaceItemAt`.
  case safeSaveCocoa = "safe-save-cocoa"
  /// `safe-save-posix <path>`: scrittura di `.<nome>.tmp`, poi `rename(2)` sopra il file.
  case safeSavePosix = "safe-save-posix"
  /// `modify-in-place <path>`: `open(O_WRONLY|O_APPEND)` e 16 byte `0xFF`.
  case modifyInPlace = "modify-in-place"
  /// `move-cross <src> <dst>`: `FileManager.moveItem`, anche fra volumi diversi.
  case moveCross = "move-cross"
  /// `delete <path>`: `unlink`.
  case delete

  /// Il numero di percorsi richiesti dall'operazione.
  public var arity: Int {
    switch self {
    case .rename, .move, .copy, .moveCross: 2
    case .safeSaveCocoa, .safeSavePosix, .modifyInPlace, .delete: 1
    }
  }

  /// I 16 byte `0xFF` che le modifiche accodano al contenuto.
  public static let appendedBytes = Data(repeating: 0xFF, count: 16)

  /// Il percorso assoluto dell'eseguibile corrente, risolto da `CommandLine.arguments[0]`: relativo
  /// alla directory corrente se contiene una barra, altrimenti cercato in `PATH`.
  public static var currentExecutable: String {
    let first = CommandLine.arguments.first ?? ""
    if first.contains("/") {
      let cwd = URL(
        filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
      return URL(filePath: first, directoryHint: .notDirectory, relativeTo: cwd)
        .absoluteURL.standardizedFileURL.fileSystemPath
    }
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    for directory in path.split(separator: ":") {
      let candidate = (String(directory) as NSString).appendingPathComponent(first)
      if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
    }
    return first
  }

  // MARK: - Lato del processo figlio

  /// Esegue l'operazione nel processo corrente: è il corpo di `fsbench external-op`.
  ///
  /// - Throws: `ExternalOpError.usage` se gli argomenti non sono `arity`;
  ///   `ExternalOpError.failed` con la chiamata e l'errore se l'operazione fallisce.
  public func perform(_ arguments: [String]) throws {
    guard arguments.count == arity else {
      throw ExternalOpError.usage(
        "external-op \(rawValue): servono \(arity) percorsi, ricevuti \(arguments.count)")
    }
    let first = arguments[0]
    switch self {
    case .rename, .move:
      try posix("rename", first) { Darwin.rename(first, arguments[1]) }
    case .copy:
      try posix("copyfile", first) {
        copyfile(first, arguments[1], nil, copyfile_flags_t(COPYFILE_ALL))
      }
    case .safeSaveCocoa:
      let url = URL(filePath: first, directoryHint: .notDirectory)
      let temp = url.deletingLastPathComponent().appending(
        path: ".\(url.lastPathComponent).fsbench-\(UUID().uuidString).tmp",
        directoryHint: .notDirectory)
      do {
        try Self.newContent(of: url).write(to: temp, options: .withoutOverwriting)
        _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
      } catch {
        try? FileManager.default.removeItem(at: temp)
        throw ExternalOpError.failed("replaceItemAt \(first): \(error.localizedDescription)")
      }
    case .safeSavePosix:
      let url = URL(filePath: first, directoryHint: .notDirectory)
      let temp = url.deletingLastPathComponent().appending(
        path: ".\(url.lastPathComponent).tmp", directoryHint: .notDirectory)
      do {
        try Self.newContent(of: url).write(to: temp, options: .withoutOverwriting)
      } catch {
        throw ExternalOpError.failed("scrittura di \(temp.fileSystemPath): \(error)")
      }
      try posix("rename", temp.fileSystemPath) { Darwin.rename(temp.fileSystemPath, first) }
    case .modifyInPlace:
      let descriptor = open(first, O_WRONLY | O_APPEND)
      guard descriptor >= 0 else { throw Self.errnoFailure("open", first) }
      defer { close(descriptor) }
      let written = Self.appendedBytes.withUnsafeBytes {
        write(descriptor, $0.baseAddress, $0.count)
      }
      guard written == Self.appendedBytes.count else { throw Self.errnoFailure("write", first) }
    case .moveCross:
      do {
        try FileManager.default.moveItem(
          at: URL(filePath: first, directoryHint: .notDirectory),
          to: URL(filePath: arguments[1], directoryHint: .notDirectory))
      } catch {
        throw ExternalOpError.failed("moveItem \(first): \(error.localizedDescription)")
      }
    case .delete:
      try posix("unlink", first) { unlink(first) }
    }
  }

  /// Il contenuto attuale di `url` seguito da `appendedBytes`: i «nuovi byte» del salvataggio.
  static func newContent(of url: URL) throws -> Data {
    var data = try Data(contentsOf: url)
    data.append(appendedBytes)
    return data
  }

  func posix(_ call: String, _ path: String, _ body: () -> Int32) throws {
    guard body() == 0 else { throw Self.errnoFailure(call, path) }
  }

  static func errnoFailure(_ call: String, _ path: String) -> ExternalOpError {
    let code = errno
    return .failed("\(call) \(path): errno \(code) (\(String(cString: strerror(code))))")
  }

  // MARK: - Lato del banco

  /// Esegue l'operazione in un **processo figlio**: `<executable> external-op <op> <argomenti>`,
  /// con `ProcessRunner`.
  ///
  /// - Parameter executable: il binario `fsbench`; per il banco è `currentExecutable`.
  /// - Throws: `ExternalOpError.childFailed` se il figlio non esce con 0.
  public func invoke(_ arguments: [String], executable: String) throws {
    let command = ["external-op", rawValue] + arguments
    let result = try ProcessRunner.run(executable, command, timeout: 60)
    guard result.succeeded else {
      throw ExternalOpError.childFailed(
        command: [executable] + command, status: result.status, stderr: result.stderr)
    }
  }
}
