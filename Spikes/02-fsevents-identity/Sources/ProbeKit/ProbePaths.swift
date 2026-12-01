import Darwin
import Foundation

/// Percorsi del pacchetto del banco, risolti dalla posizione dei sorgenti e quindi indipendenti
/// dalla directory corrente da cui viene lanciato `swift run` o il binario.
///
/// `FSBENCH_DATA_DIR` e `FSBENCH_RUNS_DIR`, quando sono impostate, sostituiscono `.data/` e
/// `runs/`: i test non toccano mai la configurazione né le esecuzioni reali. Le variabili si
/// rileggono a ogni accesso, così che un test possa impostarle durante l'esecuzione.
public enum ProbePaths {
  /// Variabile d'ambiente che sostituisce la directory dei dati.
  public static let dataDirectoryVariable = "FSBENCH_DATA_DIR"
  /// Variabile d'ambiente che sostituisce la directory delle esecuzioni.
  public static let runsVariable = "FSBENCH_RUNS_DIR"

  /// `Spikes/02-fsevents-identity`.
  public static var packageRoot: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()  // Sources/ProbeKit
      .deletingLastPathComponent()  // Sources
      .deletingLastPathComponent()  // radice del pacchetto
  }

  /// `Spikes/02-fsevents-identity/fixtures`, le fixture versionate.
  public static var fixtures: URL {
    packageRoot.appending(path: "fixtures", directoryHint: .isDirectory)
  }

  /// La directory dei dati generati: `FSBENCH_DATA_DIR` se impostata, altrimenti
  /// `Spikes/02-fsevents-identity/.data` (non versionata, `.gitignore`: `Spikes/*/.data/`).
  public static var dataDirectory: URL {
    if let override = environmentPath(dataDirectoryVariable) { return override }
    return packageRoot.appending(path: ".data", directoryHint: .isDirectory)
  }

  /// `<dati>/volumes.json`, la configurazione locale delle classi di volume (non versionata: può
  /// contenere il percorso con l'account Drive).
  public static var volumesConfig: URL {
    dataDirectory.appending(path: "volumes.json", directoryHint: .notDirectory)
  }

  /// La directory delle esecuzioni e dei JSON parziali: `FSBENCH_RUNS_DIR` se impostata,
  /// altrimenti `Spikes/02-fsevents-identity/runs` (non versionata, `.gitignore`: `Spikes/*/runs/`).
  public static var runs: URL {
    if let override = environmentPath(runsVariable) { return override }
    return packageRoot.appending(path: "runs", directoryHint: .isDirectory)
  }

  /// `Spikes/02-fsevents-identity/measurements`, la misura scelta e versionata.
  public static var measurements: URL {
    packageRoot.appending(path: "measurements", directoryHint: .isDirectory)
  }

  /// Il percorso della variabile `name`, se impostata e non vuota. Si legge con `getenv` e non con
  /// `ProcessInfo`, perché un valore impostato con `setenv` sia visto subito.
  private static func environmentPath(_ name: String) -> URL? {
    guard let raw = getenv(name) else { return nil }
    let value = String(cString: raw)
    guard !value.isEmpty else { return nil }
    return URL(filePath: value, directoryHint: .isDirectory)
  }
}
