import Darwin
import Foundation

@testable import ProbeKit

/// Copia le fixture versionate in una directory temporanea nuova, da modificare a piacere.
func fixtureCopy() throws -> URL {
  let directory = FileManager.default.temporaryDirectory
    .appending(path: "spike02-fixtures-\(UUID().uuidString)", directoryHint: .isDirectory)
  try FileManager.default.copyItem(at: ProbePaths.fixtures, to: directory)
  return directory
}

/// Serializza i test che cambiano `FSBENCH_DATA_DIR` e `FSBENCH_RUNS_DIR`: le variabili
/// d'ambiente sono del processo, e Swift Testing esegue i test in parallelo.
private let environmentLock = NSLock()

/// Esegue `body` con `FSBENCH_DATA_DIR` e `FSBENCH_RUNS_DIR` impostate su due directory temporanee
/// nuove sotto `ProbePaths.packageRoot/.data/tests/`, così che il test non tocchi mai la
/// configurazione né le esecuzioni reali.
///
/// Al termine ripristina i valori precedenti delle due variabili e rimuove le directory
/// temporanee. Il percorso passato a `body` è la radice temporanea che le contiene entrambe.
func withTemporaryDataDirectory<T>(_ body: (URL) throws -> T) throws -> T {
  environmentLock.lock()
  defer { environmentLock.unlock() }

  let root = ProbePaths.packageRoot
    .appending(path: ".data/tests/data-\(UUID().uuidString)", directoryHint: .isDirectory)
  let data = root.appending(path: "data", directoryHint: .isDirectory)
  let runs = root.appending(path: "runs", directoryHint: .isDirectory)
  try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
  try FileManager.default.createDirectory(at: runs, withIntermediateDirectories: true)

  let variables = [
    (ProbePaths.dataDirectoryVariable, data),
    (ProbePaths.runsVariable, runs),
  ]
  let previous = variables.map { name, _ in getenv(name).map { String(cString: $0) } }
  for (name, url) in variables {
    setenv(name, url.path(percentEncoded: false), 1)
  }
  defer {
    for ((name, _), value) in zip(variables, previous) {
      if let value { setenv(name, value, 1) } else { unsetenv(name) }
    }
    try? FileManager.default.removeItem(at: root)
  }
  return try body(root)
}

/// Il binario `fsbench` costruito insieme alla suite (`ProbeKitTests` dipende da `fsbench`, così
/// `swift test` lo ricostruisce): ciò che i test sul binario reale eseguono.
var fsbenchBinary: URL {
  ProbePaths.packageRoot.appending(path: ".build/debug/fsbench", directoryHint: .notDirectory)
}

/// Il binario `fsbench` non è uscito entro la scadenza di `runFsbench` ed è stato terminato.
struct FsbenchTimeout: Error, CustomStringConvertible {
  let arguments: [String]
  let timeout: TimeInterval

  var description: String {
    "fsbench \(arguments.joined(separator: " ")): scadenza di \(Int(timeout)) s superata"
  }
}

/// Esegue il binario reale `fsbench` con `args` come processo figlio e ne attende l'uscita.
///
/// L'ambiente del figlio è quello del processo di test **senza** `FSBENCH_DATA_DIR`,
/// `FSBENCH_RUNS_DIR` e `FSBENCH_TEST_ALLOW_VIRTUAL`, che altri test possono avere impostato nel
/// frattempo, più le sole variabili di `env`: ogni chiamata dichiara la propria directory dati e
/// l'eventuale eccezione dei test. Stdout e stderr vanno su due file temporanei, letti dopo l'uscita,
/// così nessuna pipe piena può bloccare il figlio.
///
/// - Throws: `FsbenchTimeout` se il figlio non esce entro `timeout` secondi (viene terminato);
///   l'errore di avvio del processo.
func runFsbench(
  _ args: [String], env: [String: String], timeout: TimeInterval = 600
) throws -> (status: Int32, stdout: String, stderr: String) {
  let scratch = FileManager.default.temporaryDirectory
    .appending(path: "fsbench-run-\(UUID().uuidString)", directoryHint: .isDirectory)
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
    ProbePaths.dataDirectoryVariable, ProbePaths.runsVariable, VolumeGuard.allowVirtualVariable,
  ] {
    environment[name] = nil
  }
  environment.merge(env) { _, new in new }

  let process = Process()
  process.executableURL = fsbenchBinary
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
    throw FsbenchTimeout(arguments: args, timeout: timeout)
  }
  return (
    process.terminationStatus,
    String(decoding: try Data(contentsOf: outURL), as: UTF8.self),
    String(decoding: try Data(contentsOf: errURL), as: UTF8.self)
  )
}

/// Un'immagine disco di prova da 64 MB, APFS o ExFAT, creata e montata senza privilegi con
/// `diskutil image` in `ProbePaths.packageRoot/.data/tests/<suite>-<UUID>/`.
///
/// L'immagine si monta **senza** `--nobrowse`: con `--nobrowse` l'archivio FSEvents del volume è
/// assente (sonda della baseline), e le prove sugli eventi non varrebbero. `eject()` va chiamato in
/// un `defer`.
struct TestImage {
  enum Format: String {
    case apfs = "APFS"
    case exfat = "ExFAT"
  }

  /// `<dati>/tests/<suite>-<UUID>`.
  let directory: URL
  /// `<directory>/img.asif`.
  let image: URL
  /// `<directory>/mnt`, il punto di montaggio.
  let mountPoint: URL
  /// Il disco intero dell'immagine agganciata (es. `disk4`), che `eject()` espelle.
  let wholeDisk: String

  static let diskutil = "/usr/sbin/diskutil"
  static let attempts = 5

  /// Crea l'immagine e la monta su `<directory>/mnt`.
  static func make(format: Format, volumeName: String, suite: String = "image") throws -> TestImage
  {
    let directory = ProbePaths.packageRoot.appending(
      path: ".data/tests/\(suite)-\(UUID().uuidString)", directoryHint: .isDirectory)
    let image = directory.appending(path: "img.asif", directoryHint: .notDirectory)
    let mountPoint = directory.appending(path: "mnt", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
    try ProcessRunner.runChecked(
      diskutil,
      [
        "image", "create", "blank", "--format", "ASIF", "--size", "64m", "--volumeName",
        volumeName, "--fs", format.rawValue, image.fileSystemPath,
      ], timeout: 120)
    var output = ""
    for attempt in 1...attempts {
      do {
        output = try ProcessRunner.runChecked(
          diskutil,
          ["image", "attach", "--mountPoint", mountPoint.fileSystemPath, image.fileSystemPath],
          timeout: 120)
        break
      } catch  where attempt < attempts {
        Thread.sleep(forTimeInterval: 1)
      }
    }
    guard
      let device = output.split(whereSeparator: \.isWhitespace).first(where: {
        $0.hasPrefix("/dev/disk")
      })
    else {
      try? FileManager.default.removeItem(at: directory)
      throw ProcessRunnerError.launchFailed(
        command: ["diskutil", "image", "attach"], reason: "nessun disco nell'uscita: \(output)")
    }
    return TestImage(
      directory: directory, image: image, mountPoint: mountPoint,
      wholeDisk: String(device.dropFirst("/dev/".count)))
  }

  /// La radice di prova `<mnt>/spike02`, creata.
  func makeRoot() throws -> URL {
    let root = mountPoint.appending(path: "spike02", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
  }

  /// Espelle il disco dell'immagine, anche se il volume è già smontato, e poi rimuove la directory.
  /// Ritenta fino a `attempts` volte: un servizio di sistema può tenere il volume per un istante.
  /// Se il disco resta agganciato la directory non si tocca, e il fallimento si stampa.
  func eject() {
    var ejected = false
    for attempt in 1...Self.attempts {
      let result = try? ProcessRunner.run(Self.diskutil, ["eject", wholeDisk], timeout: 60)
      if result?.succeeded == true || !isAttached {
        ejected = true
        break
      }
      if attempt < Self.attempts { Thread.sleep(forTimeInterval: 0.5) }
    }
    guard ejected else {
      FileHandle.standardError.write(Data("TestImage: \(wholeDisk) non espulso\n".utf8))
      return
    }
    try? FileManager.default.removeItem(at: directory)
  }

  /// Vero se il disco dell'immagine è ancora agganciato.
  var isAttached: Bool {
    (try? ProcessRunner.run(Self.diskutil, ["info", wholeDisk], timeout: 30))?.succeeded == true
  }
}
