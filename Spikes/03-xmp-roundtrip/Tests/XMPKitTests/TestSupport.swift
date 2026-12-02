import Darwin
import Foundation

@testable import XMPKit

// Helper della suite, copiati da `Spikes/02-fsevents-identity/Tests/ProbeKitTests/TestSupport.swift`
// e adattati ai due eseguibili di questo banco, non importati.

/// Copia le fixture versionate in una directory temporanea nuova, da modificare a piacere.
func fixtureCopy() throws -> URL {
  let directory = FileManager.default.temporaryDirectory
    .appending(path: "spike03-fixtures-\(UUID().uuidString)", directoryHint: .isDirectory)
  try FileManager.default.copyItem(at: XMPPaths.fixtures, to: directory)
  return directory
}

/// I byte di una fixture versionata, letti senza copiarla.
func fixtureData(_ fileName: String) throws -> Data {
  try Data(contentsOf: XMPPaths.fixtures.appending(path: fileName, directoryHint: .notDirectory))
}

/// Serializza i test che cambiano `XMPBENCH_DATA_DIR` e `XMPBENCH_RUNS_DIR`: le variabili
/// d'ambiente sono del processo, e Swift Testing esegue i test in parallelo.
private let environmentLock = NSLock()

/// Esegue `body` con `XMPBENCH_DATA_DIR` e `XMPBENCH_RUNS_DIR` impostate su due directory
/// temporanee nuove sotto `XMPPaths.packageRoot/.data/tests/`, così che il test non tocchi mai le
/// esecuzioni reali né le misure versionate.
///
/// Al termine ripristina i valori precedenti delle due variabili e rimuove le directory
/// temporanee. Il percorso passato a `body` è la radice temporanea che le contiene entrambe.
func withTemporaryDataDirectory<T>(_ body: (URL) throws -> T) throws -> T {
  environmentLock.lock()
  defer { environmentLock.unlock() }

  let root = XMPPaths.packageRoot
    .appending(path: ".data/tests/data-\(UUID().uuidString)", directoryHint: .isDirectory)
  let data = root.appending(path: "data", directoryHint: .isDirectory)
  let runs = root.appending(path: "runs", directoryHint: .isDirectory)
  try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
  try FileManager.default.createDirectory(at: runs, withIntermediateDirectories: true)

  let variables = [
    (XMPPaths.dataDirectoryVariable, data),
    (XMPPaths.runsVariable, runs),
  ]
  let previous = variables.map { name, _ in getenv(name).map { String(cString: $0) } }
  for (name, url) in variables {
    setenv(name, url.fileSystemPath, 1)
  }
  defer {
    for ((name, _), value) in zip(variables, previous) {
      if let value { setenv(name, value, 1) } else { unsetenv(name) }
    }
    try? FileManager.default.removeItem(at: root)
  }
  return try body(root)
}

/// Il binario `xmpbench` costruito insieme alla suite (`XMPKitTests` dipende da `xmpbench`, così
/// `swift test` lo ricostruisce): ciò che i test sul binario reale eseguono.
var xmpbenchBinary: URL {
  XMPPaths.packageRoot.appending(path: ".build/debug/xmpbench", directoryHint: .notDirectory)
}

/// Il binario `xmpwriter` costruito insieme alla suite, per la stessa ragione.
var xmpwriterBinary: URL {
  XMPPaths.packageRoot.appending(path: ".build/debug/xmpwriter", directoryHint: .notDirectory)
}

/// Un binario del banco non è uscito entro la scadenza di `runBinary` ed è stato terminato.
struct BinaryTimeout: Error, CustomStringConvertible {
  let executable: String
  let arguments: [String]
  let timeout: TimeInterval

  var description: String {
    "\(executable) \(arguments.joined(separator: " ")): scadenza di \(Int(timeout)) s superata"
  }
}

/// Esegue il binario reale `executable` con `args` come processo figlio e ne attende l'uscita.
///
/// L'ambiente del figlio è quello del processo di test **senza** le variabili del banco
/// (`XMPBENCH_DATA_DIR`, `XMPBENCH_RUNS_DIR`, `XMPWRITER_PATH`, `XMPBENCH_PATH`), che altri test
/// possono avere impostato nel frattempo, più le sole variabili di `env`: ogni chiamata dichiara
/// le proprie directory. Stdout e stderr vanno su due file temporanei, letti dopo l'uscita, così
/// nessuna pipe piena può bloccare il figlio.
///
/// - Throws: `BinaryTimeout` se il figlio non esce entro `timeout` secondi (viene terminato);
///   l'errore di avvio del processo.
func runBinary(
  _ executable: URL, _ args: [String], env: [String: String] = [:], timeout: TimeInterval = 600
) throws -> (status: Int32, stdout: String, stderr: String) {
  let scratch = FileManager.default.temporaryDirectory
    .appending(path: "spike03-run-\(UUID().uuidString)", directoryHint: .isDirectory)
  try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: scratch) }
  let outURL = scratch.appending(path: "stdout", directoryHint: .notDirectory)
  let errURL = scratch.appending(path: "stderr", directoryHint: .notDirectory)
  FileManager.default.createFile(atPath: outURL.fileSystemPath, contents: nil)
  FileManager.default.createFile(atPath: errURL.fileSystemPath, contents: nil)
  let outHandle = try FileHandle(forWritingTo: outURL)
  let errHandle = try FileHandle(forWritingTo: errURL)
  defer {
    try? outHandle.close()
    try? errHandle.close()
  }

  var environment = ProcessInfo.processInfo.environment
  for name in [
    XMPPaths.dataDirectoryVariable, XMPPaths.runsVariable, XMPPaths.xmpwriterVariable,
    XMPPaths.xmpbenchVariable,
  ] {
    environment[name] = nil
  }
  environment.merge(env) { _, new in new }

  let process = Process()
  process.executableURL = executable
  process.arguments = args
  process.environment = environment
  process.standardInput = FileHandle.nullDevice
  process.standardOutput = outHandle
  process.standardError = errHandle
  let exited = DispatchSemaphore(value: 0)
  process.terminationHandler = { _ in exited.signal() }
  try process.run()
  if exited.wait(timeout: .now() + timeout) == .timedOut {
    process.terminate()
    if exited.wait(timeout: .now() + 5) == .timedOut {
      kill(process.processIdentifier, SIGKILL)
      _ = exited.wait(timeout: .now() + 5)
    }
    throw BinaryTimeout(
      executable: executable.lastPathComponent, arguments: args, timeout: timeout)
  }
  return (
    process.terminationStatus,
    String(decoding: try Data(contentsOf: outURL), as: UTF8.self),
    String(decoding: try Data(contentsOf: errURL), as: UTF8.self)
  )
}

/// Una directory dei dati e una delle esecuzioni temporanee per il binario reale `xmpbench`, sotto
/// la directory temporanea del sistema: mai `.data/`, `runs/` o `measurements/` del pacchetto.
struct BenchDirectories {
  /// La radice che contiene `data` e `runs`.
  let root: URL
  /// Il valore di `XMPBENCH_DATA_DIR`.
  let data: URL
  /// Il valore di `XMPBENCH_RUNS_DIR`.
  let runs: URL

  /// Crea una radice nuova con le due directory vuote.
  init() throws {
    root = FileManager.default.temporaryDirectory
      .appending(path: "spike03-bench-\(UUID().uuidString)", directoryHint: .isDirectory)
    data = root.appending(path: "data", directoryHint: .isDirectory)
    runs = root.appending(path: "runs", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: runs, withIntermediateDirectories: true)
  }

  /// Le due variabili d'ambiente che puntano il banco su queste directory.
  var environment: [String: String] {
    [
      XMPPaths.dataDirectoryVariable: data.fileSystemPath,
      XMPPaths.runsVariable: runs.fileSystemPath,
    ]
  }

  /// Rimuove la radice e tutto ciò che il banco vi ha scritto.
  func remove() {
    try? FileManager.default.removeItem(at: root)
  }
}

/// Esegue il binario reale `xmpbench`: vedi `runBinary`.
///
/// `XMPBENCH_DATA_DIR` e `XMPBENCH_RUNS_DIR` puntano sempre su directory temporanee: quelle di
/// `env`, quando le dichiara (di solito `BenchDirectories.environment`, da ispezionare dopo), e
/// altrimenti due directory nuove create per questa sola chiamata e rimosse dopo l'uscita. Il
/// binario non scrive quindi mai in `.data/` o in `runs/` del pacchetto.
func runXmpbench(
  _ args: [String], env: [String: String] = [:], timeout: TimeInterval = 600
) throws -> (status: Int32, stdout: String, stderr: String) {
  var environment = env
  var scratch: BenchDirectories?
  if environment[XMPPaths.dataDirectoryVariable] == nil
    || environment[XMPPaths.runsVariable] == nil
  {
    let directories = try BenchDirectories()
    scratch = directories
    environment.merge(directories.environment) { provided, _ in provided }
  }
  defer { scratch?.remove() }
  return try runBinary(xmpbenchBinary, args, env: environment, timeout: timeout)
}

// MARK: - Lettura di RESULT.md

/// Lettura delle sezioni e delle tabelle markdown di `RESULT.md`, per `ResultTraceabilityTests`.
///
/// `section`, `subsection`, `tableRows`, `cells`, `table`, `unquoted`, `quotedTokens` e
/// `bijection` sono copiati da `Spikes/02-fsevents-identity/Tests/ProbeKitTests/
/// ResultTraceabilityTests.swift` (che a sua volta li copia da `Spikes/04-crash-recovery`), non
/// importati; `bulletValues` e `bulletList` sono aggiunti qui.
enum ResultDocument {
  /// Il testo della sezione `## <title>`, fino alla sezione successiva dello stesso livello; `nil`
  /// se manca.
  static func section(_ title: String, in document: String) -> String? {
    let lines = document.components(separatedBy: "\n")
    guard let start = lines.firstIndex(where: { $0 == "## \(title)" }) else { return nil }
    let end = lines[(start + 1)...].firstIndex { $0.hasPrefix("## ") } ?? lines.count
    return lines[start..<end].joined(separator: "\n")
  }

  /// Il testo di una sottosezione `### <title>` di `text`, fino al titolo successivo di qualunque
  /// livello; `nil` se manca.
  static func subsection(_ title: String, in text: String) -> String? {
    let lines = text.components(separatedBy: "\n")
    guard let start = lines.firstIndex(where: { $0 == "### \(title)" }) else { return nil }
    let end = lines[(start + 1)...].firstIndex { $0.hasPrefix("#") } ?? lines.count
    return lines[(start + 1)..<end].joined(separator: "\n")
  }

  /// L'intestazione e le righe della tabella che segue la riga che comincia con `header`, come
  /// celle senza spazi ai bordi; `nil` se l'intestazione manca. La tabella finisce alla prima riga
  /// che non comincia con `|`.
  static func tableRows(in text: String, header: String) -> (header: [String], rows: [[String]])? {
    var rows: [[String]] = []
    var headerCells: [String]?
    var inTable = false
    for line in text.components(separatedBy: "\n") {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if headerCells == nil, trimmed.hasPrefix(header) {
        headerCells = cells(of: trimmed)
        inTable = true
        continue
      }
      guard inTable else { continue }
      guard trimmed.hasPrefix("|") else {
        inTable = false
        continue
      }
      if trimmed.hasPrefix("|---") { continue }
      rows.append(cells(of: trimmed))
    }
    return headerCells.map { ($0, rows) }
  }

  /// Le celle di una riga di tabella.
  static func cells(of line: String) -> [String] {
    line.trimmingCharacters(in: .whitespaces)
      .split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast()
      .map { $0.trimmingCharacters(in: .whitespaces) }
  }

  /// Le righe ben formate della tabella di una sezione, individuata dal titolo della sezione e
  /// dall'inizio dell'intestazione. Una sezione o una tabella assente, o una riga con un numero di
  /// colonne diverso da quello dell'intestazione, è un rilievo; le righe malformate sono escluse
  /// dai confronti successivi.
  static func table(
    _ title: String, header: String, in document: String, findings: inout [String]
  ) -> (header: [String], rows: [[String]]) {
    guard let text = section(title, in: document) else {
      findings.append("§ \(title): sezione assente")
      return ([], [])
    }
    guard let parsed = tableRows(in: text, header: header) else {
      findings.append("§ \(title): tabella «\(header)» assente")
      return ([], [])
    }
    var wellFormed: [[String]] = []
    for row in parsed.rows {
      if row.count == parsed.header.count {
        wellFormed.append(row)
      } else {
        findings.append(
          "§ \(title): riga «\(row.first ?? "")» con \(row.count) colonne invece di "
            + "\(parsed.header.count)")
      }
    }
    return (parsed.header, wellFormed)
  }

  /// Il testo fra apici inversi, se `text` è tutto fra apici inversi; altrimenti `text`.
  static func unquoted(_ text: String) -> String {
    guard text.count >= 2, text.hasPrefix("`"), text.hasSuffix("`") else { return text }
    return String(text.dropFirst().dropLast())
  }

  /// I testi fra apici inversi di `text`, nell'ordine.
  static func quotedTokens(_ text: String) -> [String] {
    text.matches(of: /`([^`]+)`/).map { String($0.1) }
  }

  /// Corrispondenza biunivoca fra le chiavi delle righe e le chiavi attese.
  static func bijection(_ rowKeys: [String], _ expectedKeys: [String], context: String)
    -> [String]
  {
    var findings: [String] = []
    for key in expectedKeys where !rowKeys.contains(key) {
      findings.append("\(context): manca la riga di \(key)")
    }
    for key in rowKeys where !expectedKeys.contains(key) {
      findings.append("\(context): riga senza corrispondenza nel JSON: \(key)")
    }
    let repeated = Dictionary(grouping: rowKeys, by: { $0 }).filter { $0.value.count > 1 }.keys
    for key in repeated.sorted() {
      findings.append("\(context): riga ripetuta: \(key)")
    }
    return findings
  }

  /// I valori delle voci `- <label>: <valore>` di `text`, nell'ordine.
  static func bulletValues(_ label: String, in text: String) -> [String] {
    let prefix = "- \(label): "
    return text.components(separatedBy: "\n").filter { $0.hasPrefix(prefix) }
      .map { String($0.dropFirst(prefix.count)) }
  }

  /// Le voci `- <testo>` dell'elenco che segue la prima riga di `text` che comincia con
  /// `introduction`, saltate le righe vuote; `nil` se quella riga manca.
  static func bulletList(after introduction: String, in text: String) -> [String]? {
    let lines = text.components(separatedBy: "\n")
    guard let start = lines.firstIndex(where: { $0.hasPrefix(introduction) }) else { return nil }
    var items: [String] = []
    for line in lines[(start + 1)...] {
      if line.hasPrefix("- ") {
        items.append(String(line.dropFirst(2)))
      } else if !line.trimmingCharacters(in: .whitespaces).isEmpty || !items.isEmpty {
        break
      }
    }
    return items
  }
}
