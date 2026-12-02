import Darwin
import Foundation

/// Percorsi del pacchetto del banco, risolti dalla posizione dei sorgenti e quindi indipendenti
/// dalla directory corrente da cui viene lanciato `swift run` o il binario.
///
/// `XMPBENCH_DATA_DIR` e `XMPBENCH_RUNS_DIR`, quando sono impostate, sostituiscono `.data/` e
/// `runs/`: i test non toccano mai le esecuzioni reali. `XMPWRITER_PATH` e `XMPBENCH_PATH`
/// sostituiscono i due eseguibili. Le variabili si rileggono a ogni accesso, così che un test
/// possa impostarle durante l'esecuzione.
///
/// Modello ripreso da `Spikes/02-fsevents-identity/Sources/ProbeKit/ProbePaths.swift`, copiato e
/// non importato.
public enum XMPPaths {
  /// Variabile d'ambiente che sostituisce la directory dei dati.
  public static let dataDirectoryVariable = "XMPBENCH_DATA_DIR"
  /// Variabile d'ambiente che sostituisce la directory delle esecuzioni.
  public static let runsVariable = "XMPBENCH_RUNS_DIR"
  /// Variabile d'ambiente che sostituisce l'eseguibile dello scrittore simulato.
  public static let xmpwriterVariable = "XMPWRITER_PATH"
  /// Variabile d'ambiente che sostituisce l'eseguibile del banco.
  public static let xmpbenchVariable = "XMPBENCH_PATH"

  /// `Spikes/03-xmp-roundtrip`.
  public static var packageRoot: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()  // Sources/XMPKit
      .deletingLastPathComponent()  // Sources
      .deletingLastPathComponent()  // radice del pacchetto
  }

  /// `Spikes/03-xmp-roundtrip/fixtures`, le fixture versionate.
  public static var fixtures: URL {
    packageRoot.appending(path: "fixtures", directoryHint: .isDirectory)
  }

  /// `Spikes/03-xmp-roundtrip/measurements`, la misura scelta e versionata.
  public static var measurements: URL {
    packageRoot.appending(path: "measurements", directoryHint: .isDirectory)
  }

  /// La directory dei dati generati: `XMPBENCH_DATA_DIR` se impostata, altrimenti
  /// `Spikes/03-xmp-roundtrip/.data` (non versionata, `.gitignore`: `Spikes/*/.data/`).
  public static var dataDirectory: URL {
    if let override = environmentPath(dataDirectoryVariable, directoryHint: .isDirectory) {
      return override
    }
    return packageRoot.appending(path: ".data", directoryHint: .isDirectory)
  }

  /// La directory delle esecuzioni: `XMPBENCH_RUNS_DIR` se impostata, altrimenti
  /// `Spikes/03-xmp-roundtrip/runs` (non versionata, `.gitignore`: `Spikes/*/runs/`).
  public static var runs: URL {
    if let override = environmentPath(runsVariable, directoryHint: .isDirectory) {
      return override
    }
    return packageRoot.appending(path: "runs", directoryHint: .isDirectory)
  }

  /// L'eseguibile dello scrittore simulato: `XMPWRITER_PATH` se impostata, altrimenti `xmpwriter`
  /// accanto all'eseguibile corrente.
  public static var xmpwriterExecutable: URL {
    if let override = environmentPath(xmpwriterVariable, directoryHint: .notDirectory) {
      return override
    }
    return siblingExecutable("xmpwriter")
  }

  /// L'eseguibile del banco: `XMPBENCH_PATH` se impostata, altrimenti `xmpbench` accanto
  /// all'eseguibile corrente.
  public static var xmpbenchExecutable: URL {
    if let override = environmentPath(xmpbenchVariable, directoryHint: .notDirectory) {
      return override
    }
    return siblingExecutable("xmpbench")
  }

  /// `name` nella directory dell'eseguibile corrente, cioè di `CommandLine.arguments[0]` reso
  /// assoluto rispetto alla directory corrente e con i collegamenti simbolici risolti. Se
  /// `arguments[0]` non contiene una barra, il processo è stato trovato nel `PATH`, e vale
  /// `Bundle.main.executableURL`.
  private static func siblingExecutable(_ name: String) -> URL {
    let invoked = CommandLine.arguments.first ?? ""
    let current: URL
    if invoked.contains("/") {
      current = URL(fileURLWithPath: invoked).standardizedFileURL.resolvingSymlinksInPath()
    } else if let executable = Bundle.main.executableURL {
      current = executable.resolvingSymlinksInPath()
    } else {
      current = URL(fileURLWithPath: invoked)
    }
    return current.deletingLastPathComponent()
      .appending(path: name, directoryHint: .notDirectory)
  }

  /// Il percorso della variabile `name`, se impostata e non vuota. Si legge con `getenv` e non con
  /// `ProcessInfo`, perché un valore impostato con `setenv` sia visto subito.
  private static func environmentPath(_ name: String, directoryHint: URL.DirectoryHint) -> URL? {
    guard let raw = getenv(name) else { return nil }
    let value = String(cString: raw)
    guard !value.isEmpty else { return nil }
    return URL(filePath: value, directoryHint: directoryHint)
  }
}

extension URL {
  /// Percorso del file system, senza codifica percentuale e senza la barra finale che
  /// `path(percentEncoded:)` aggiunge agli URL di directory: `/a/b/lavoro`, non `/a/b/lavoro/`.
  /// Copiato da `Spikes/02-fsevents-identity`, non importato.
  public var fileSystemPath: String {
    var path = self.path(percentEncoded: false)
    while path.count > 1, path.hasSuffix("/") { path.removeLast() }
    return path
  }
}
