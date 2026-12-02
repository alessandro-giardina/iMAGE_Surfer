import Foundation
import XMPKit

// Lo scrittore simulato del cancello n°3 (US-003, AC-2): un processo separato che sostituisce lo
// stesso sidecar del banco, partecipando al coordinamento di sistema (`NSFileCoordinator`) oppure
// ignorandolo deliberatamente. È uno scrittore simulato generico del cancello n°3, non imita alcuno
// strumento reale: nessun nome, `CreatorTool` o comportamento di Bridge, Lightroom, darktable,
// digiKam o altri.
//
// Stampa `PRONTO` e svuota lo stdout subito prima di chiedere il coordinamento, o di scrivere; alla
// fine stampa una sola riga JSON con il `WriterReport` ed esce con 0. Uso errato: stato 2. Sidecar
// `conserva` malformato: stato 4, senza scrivere. Errore di sistema o del coordinatore: stato 1.
// Il comportamento è in `XMPKit/SimulatedWriter.swift`.

let usage = """
  uso: xmpwriter --target <sidecar> --mode coordinata|non-coordinata --content conserva|cieco
                 --mark <id> [--hold-ms N]

  Scrittore simulato generico del cancello n°3, non imita alcuno strumento reale (US-003,
  ADR-013). Sostituisce <sidecar> con un temporaneo nella stessa cartella più rename(2).

    --mode coordinata       lettura, attesa e scrittura dentro un solo blocco NSFileCoordinator
                            (.forReplacing), che attende chi tiene il coordinamento
    --mode non-coordinata   gli stessi passi senza coordinatore
    --content conserva      rilegge il sidecar, imposta simw:Mark e conserva tutto il resto; un
                            sidecar assente nasce dal modello minimo
    --content cieco         scrive senza leggere un pacchetto fisso con xmp:Rating="5",
                            xmp:Label="Green" e simw:Mark
    --mark <id>             il valore di simw:Mark (namespace
                            http://example.com/ns/scrittore-simulato/1.0/)
    --hold-ms N             millisecondi di attesa dopo la lettura e prima della scrittura
                            (predefinito 0)

  Stampa PRONTO subito prima di chiedere il coordinamento, o di scrivere, poi una riga JSON con
  mode, content, mark, pid, startedAt, readyAt, enteredAt (solo coordinata), wroteAt e
  writtenSha256; gli istanti sono secondi dall'epoca. Stati d'uscita: 0 scritto, 1 errore di
  sistema, 2 uso errato, 4 sidecar malformato con --content conserva (nessuna scrittura).
  """

func fail(_ message: String, status: Int32) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(status)
}

func usageError(_ message: String) -> Never {
  fail("\(message)\n\n\(usage)", status: SimulatedWriter.usageStatus)
}

var arguments = CommandLine.arguments.dropFirst()
if arguments.contains("--help") || arguments.contains("-h") {
  print(usage)
  exit(0)
}

var target: URL?
var mode: WriterMode?
var content: WriterContent?
var mark: String?
var holdMs = 0

while let option = arguments.popFirst() {
  guard let value = arguments.popFirst() else { usageError("valore mancante per \(option)") }
  switch option {
  case "--target":
    guard !value.isEmpty else { usageError("--target vuoto") }
    target = URL(filePath: value, directoryHint: .notDirectory)
  case "--mode":
    guard let parsed = WriterMode(rawValue: value) else {
      usageError("--mode non valido: \(value)")
    }
    mode = parsed
  case "--content":
    guard let parsed = WriterContent(rawValue: value) else {
      usageError("--content non valido: \(value)")
    }
    content = parsed
  case "--mark":
    guard !value.isEmpty else { usageError("--mark vuoto") }
    mark = value
  case "--hold-ms":
    guard let parsed = Int(value), parsed >= 0 else {
      usageError("--hold-ms non valido: \(value)")
    }
    holdMs = parsed
  default:
    usageError("opzione sconosciuta: \(option)")
  }
}

guard let target else { usageError("manca --target") }
guard let mode else { usageError("manca --mode") }
guard let content else { usageError("manca --content") }
guard let mark else { usageError("manca --mark") }

do {
  let report = try SimulatedWriter.run(
    target: target, mode: mode, content: content, mark: mark, holdMs: holdMs
  ) {
    print(SimulatedWriter.readyLine)
    fflush(stdout)
  }
  print(try SimulatedWriter.reportLine(report))
  fflush(stdout)
  exit(0)
} catch let error as SimulatedWriterError {
  fail("xmpwriter: \(error.description)", status: error.exitStatus)
} catch {
  fail("xmpwriter: \(error.localizedDescription)", status: SimulatedWriter.failureStatus)
}
