import Foundation
import XMPKit

// Il banco del cancello n°3: fa la parte dell'app, un sottocomando per azione. Dispatcher senza
// librerie, sul modello di `Spikes/02-fsevents-identity/Sources/fsbench/main.swift`.

let usage = """
  uso: xmpbench <sottocomando> [opzioni]

  Sottocomandi:
    make-fixtures [--force]   genera le sei immagini in fixtures/ e scrive MANIFEST.json con
                              tutti e dieci i file; i quattro sidecar sono scritti a mano e
                              devono esistere; senza --force rifiuta di sovrascrivere
    verify-fixtures           confronta le fixture con MANIFEST.json: esce con 0 se coincidono,
                              con 1 nominando il primo file divergente
    judge --image <percorso> (--rating N | --reject on|off) [--strategy rename|swap]
          [--state-dir <dir>]
                              registra un giudizio nel sidecar <percorso>.xmp con il protocollo
                              di scrittura coordinato; la versione nota è il sidecar letto
                              all'avvio; --strategy predefinita rename, --state-dir predefinita
                              <dati>/stato. Esce con 0 per scritto o ribasato, con 3 per un
                              conflitto o un'interferenza, con 4 per un sidecar malformato
    read --image <percorso>   legge il giudizio dal sidecar <percorso>.xmp; esce con 4 se è
                              malformato
    roundtrip [--repetitions 5] [--unknown-trials 20]
                              le prove da R01 a R07 su copie nuove delle fixture: una riga
                              PROVA per ripetizione, CAMPO per campo sconosciuto, MALFORMATO;
                              scrive il parziale runs/<measurementId>-roundtrip.json
    interference [--mode m] [--point p] [--strategy s] [--content c] [--repetitions 20]
          [--grace-ms 200]
                              le celle delle intrusioni con xmpwriter come processo separato;
                              ogni filtro omesso vale tutte le opzioni: --mode coordinata|
                              non-coordinata, --point P1-prima-del-controllo|
                              P2-fra-controllo-e-sostituzione|P3-fra-sostituzione-e-verifica|
                              P4-dopo-la-verifica, --strategy rename|swap, --content
                              conserva|cieco; una riga INTERFERENZA per ripetizione; scrive il
                              parziale runs/<measurementId>-interference.json
    run-all [--repetitions 20] [--unknown-trials 20] [--grace-ms 200] [--keep-work]
                              roundtrip (5 ripetizioni per prova) e le 32 celle; scrive
                              runs/<measurementId>.json e stampa ESITO ADR-013 <esito>, i
                              MOTIVO e MISURA <percorso>; --keep-work conserva l'area di lavoro
                              <dati>/lavoro/<measurementId>/

  Un intruso che non parte, non esce entro 10 s o esce con stato diverso da 0 è un errore del
  banco: l'esecuzione si interrompe nominando la cella e la ripetizione, senza scrivere il JSON.

  Variabili d'ambiente:
    XMPBENCH_DATA_DIR         sostituisce la directory dei dati (predefinita: .data/)
    XMPBENCH_RUNS_DIR         sostituisce la directory delle esecuzioni (predefinita: runs/)
    XMPWRITER_PATH            sostituisce l'eseguibile dello scrittore simulato (predefinito:
                              xmpwriter accanto a questo eseguibile)

  Banco del cancello n°3 (US-003, ADR-013).
  """

func fail(_ message: String, status: Int32) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(status)
}

enum Subcommand: String, CaseIterable {
  case makeFixtures = "make-fixtures"
  case verifyFixtures = "verify-fixtures"
  case judge
  case read
  case roundtrip
  case interference
  case runAll = "run-all"
}

/// Il valore di un'opzione `--nome valore`: rifiuta un valore mancante.
func optionValue(_ option: String, in arguments: inout ArraySlice<String>) -> String {
  guard let value = arguments.first else {
    fail("valore mancante per \(option)\n\n\(usage)", status: 2)
  }
  arguments = arguments.dropFirst()
  return value
}

/// La riga di un sidecar malformato, che il banco non riscrive.
func malformedLine(sidecar: URL, reason: String) -> String {
  "MALFORMATO \(sidecar.lastPathComponent) motivo=\(TerminalLine.quoted(reason)) riscritto=no"
}

/// L'immagine di `--image`, che deve esistere: il banco non la scrive mai.
func existingImage(_ path: String?, for subcommand: Subcommand) -> URL {
  guard let path else {
    fail("\(subcommand.rawValue): --image obbligatorio\n\n\(usage)", status: 2)
  }
  let image = URL(fileURLWithPath: path)
  guard FileManager.default.fileExists(atPath: image.fileSystemPath) else {
    fail("\(subcommand.rawValue): immagine inesistente: \(image.fileSystemPath)", status: 2)
  }
  return image
}

/// I byte del sidecar di `image`, oppure `nil` se non esiste.
func sidecarData(of image: URL, for subcommand: Subcommand) -> Data? {
  let sidecar = SidecarNaming.sidecarURL(for: image)
  guard FileManager.default.fileExists(atPath: sidecar.fileSystemPath) else { return nil }
  do {
    return try Data(contentsOf: sidecar)
  } catch {
    fail("xmpbench \(subcommand.rawValue): \(error.localizedDescription)", status: 1)
  }
}

/// Il valore intero di un'opzione, almeno `minimum`.
func integerOption(
  _ option: String, in arguments: inout ArraySlice<String>, minimum: Int, for subcommand: Subcommand
) -> Int {
  let value = optionValue(option, in: &arguments)
  guard let parsed = Int(value), parsed >= minimum else {
    fail(
      "\(subcommand.rawValue): \(option) vuole un intero da \(minimum) in su, non \(value)",
      status: 2)
  }
  return parsed
}

/// Il valore di un'opzione fra i `rawValue` di `T`.
func choiceOption<T: RawRepresentable & CaseIterable>(
  _ option: String, in arguments: inout ArraySlice<String>, for subcommand: Subcommand
) -> T where T.RawValue == String {
  let value = optionValue(option, in: &arguments)
  guard let parsed = T(rawValue: value) else {
    let choices = T.allCases.map(\.rawValue).joined(separator: "|")
    fail("\(subcommand.rawValue): \(option) vuole \(choices), non \(value)", status: 2)
  }
  return parsed
}

/// Stampa una riga e svuota lo stdout: un errore del banco non perde le righe già prodotte.
func emit(_ line: String) {
  print(line)
  fflush(stdout)
}

/// Rifiuta ogni argomento residuo di un sottocomando che non ne accetta.
func rejectArguments(_ arguments: ArraySlice<String>, for subcommand: Subcommand) {
  if let argument = arguments.first {
    fail("argomento sconosciuto per \(subcommand.rawValue): \(argument)\n\n\(usage)", status: 2)
  }
}

let arguments = CommandLine.arguments.dropFirst()
guard let name = arguments.first else { fail(usage, status: 2) }
guard let subcommand = Subcommand(rawValue: name) else {
  fail("sottocomando sconosciuto: \(name)\n\n\(usage)", status: 2)
}
var rest = arguments.dropFirst()

switch subcommand {
case .makeFixtures:
  var force = false
  if rest.first == "--force" {
    force = true
    rest = rest.dropFirst()
  }
  rejectArguments(rest, for: subcommand)
  do {
    let manifest = try makeFixtures(into: XMPPaths.fixtures, force: force)
    for entry in manifest.files {
      print("FIXTURE \(entry.path) sha256=\(entry.sha256) size=\(entry.size)")
    }
  } catch {
    fail("xmpbench make-fixtures: \(error.localizedDescription)", status: 1)
  }

case .verifyFixtures:
  rejectArguments(rest, for: subcommand)
  do {
    let manifest = try verifyFixtures(at: XMPPaths.fixtures)
    print("FIXTURE ok \(manifest.files.count) file")
  } catch {
    fail("xmpbench verify-fixtures: \(error.localizedDescription)", status: 1)
  }

case .judge:
  var imagePath: String?
  var change: JudgmentChange?
  var strategy = ReplaceStrategy.rename
  var stateDirectory: URL?
  while let option = rest.first {
    rest = rest.dropFirst()
    switch option {
    case "--image":
      imagePath = optionValue(option, in: &rest)
    case "--rating", "--reject":
      guard change == nil else {
        fail("judge: --rating e --reject si escludono\n\n\(usage)", status: 2)
      }
      let value = optionValue(option, in: &rest)
      if option == "--rating" {
        guard let rating = Int(value), JudgmentChange.ratingRange.contains(rating) else {
          fail("judge: --rating vuole un intero da 0 a 5, non \(value)", status: 2)
        }
        change = .setRating(rating)
      } else {
        switch value {
        case "on": change = .markReject
        case "off": change = .unmarkReject
        default: fail("judge: --reject vuole on oppure off, non \(value)", status: 2)
        }
      }
    case "--strategy":
      let value = optionValue(option, in: &rest)
      guard let parsed = ReplaceStrategy(rawValue: value) else {
        fail("judge: --strategy vuole rename oppure swap, non \(value)", status: 2)
      }
      strategy = parsed
    case "--state-dir":
      stateDirectory = URL(
        fileURLWithPath: optionValue(option, in: &rest), isDirectory: true)
    default:
      fail("argomento sconosciuto per judge: \(option)\n\n\(usage)", status: 2)
    }
  }
  guard let change else {
    fail("judge: serve --rating oppure --reject\n\n\(usage)", status: 2)
  }
  let image = existingImage(imagePath, for: subcommand)
  let sidecar = SidecarNaming.sidecarURL(for: image)
  let knownDigest = sidecarData(of: image, for: subcommand).map(Fixtures.sha256Hex(of:))
  let record = SidecarWriter.write(
    change: change, image: image, knownDigest: knownDigest, strategy: strategy,
    stateDirectory: stateDirectory
      ?? XMPPaths.dataDirectory.appending(path: "stato", directoryHint: .isDirectory))
  if record.outcome == .malformed {
    print(malformedLine(sidecar: sidecar, reason: record.reason ?? ""))
    exit(4)
  }
  var line =
    "GIUDIZIO \(image.lastPathComponent) esito=\(record.outcome.rawValue) "
    + "sidecar=\(sidecar.lastPathComponent) strategia=\(strategy.rawValue) pid=\(getpid())"
  if let reason = record.reason { line += " motivo=\(TerminalLine.quoted(reason))" }
  print(line)
  exit(record.outcome.isClean ? 0 : 3)

case .read:
  var imagePath: String?
  while let option = rest.first {
    rest = rest.dropFirst()
    guard option == "--image" else {
      fail("argomento sconosciuto per read: \(option)\n\n\(usage)", status: 2)
    }
    imagePath = optionValue(option, in: &rest)
  }
  let image = existingImage(imagePath, for: subcommand)
  let sidecar = SidecarNaming.sidecarURL(for: image)
  var judgment = Judgment(rating: nil, rejected: false, label: nil, labelBeforeReject: nil)
  if let data = sidecarData(of: image, for: subcommand) {
    do {
      judgment = Judgment.read(try XMPPacket(data: data))
    } catch {
      print(malformedLine(sidecar: sidecar, reason: error.reason))
      exit(4)
    }
  }
  print(
    "LETTURA \(image.lastPathComponent) rating=\(judgment.rating.map(String.init) ?? "assente") "
      + "scarto=\(judgment.rejected ? "si" : "no") etichetta=\(judgment.label ?? "assente") "
      + "etichetta-precedente=\(judgment.labelBeforeReject ?? "assente")")

case .roundtrip:
  var repetitions = RoundtripTrials.defaultRepetitions
  var unknownTrials = RoundtripTrials.defaultUnknownTrials
  while let option = rest.first {
    rest = rest.dropFirst()
    switch option {
    case "--repetitions":
      repetitions = integerOption(option, in: &rest, minimum: 1, for: subcommand)
    case "--unknown-trials":
      unknownTrials = integerOption(option, in: &rest, minimum: 1, for: subcommand)
    default:
      fail("argomento sconosciuto per roundtrip: \(option)\n\n\(usage)", status: 2)
    }
  }
  do {
    try RunAll.roundtrip(repetitions: repetitions, unknownTrials: unknownTrials, print: emit)
  } catch {
    fail("xmpbench roundtrip: \(error.localizedDescription)", status: 1)
  }

case .interference:
  var mode: WriterMode?
  var point: WritePoint?
  var strategy: ReplaceStrategy?
  var content: WriterContent?
  var repetitions = InterferenceTrials.defaultRepetitions
  var graceMs = InterferenceTrials.defaultGraceMs
  while let option = rest.first {
    rest = rest.dropFirst()
    switch option {
    case "--mode": mode = choiceOption(option, in: &rest, for: subcommand)
    case "--point": point = choiceOption(option, in: &rest, for: subcommand)
    case "--strategy": strategy = choiceOption(option, in: &rest, for: subcommand)
    case "--content": content = choiceOption(option, in: &rest, for: subcommand)
    case "--repetitions":
      repetitions = integerOption(option, in: &rest, minimum: 1, for: subcommand)
    case "--grace-ms":
      graceMs = integerOption(option, in: &rest, minimum: 0, for: subcommand)
    default:
      fail("argomento sconosciuto per interference: \(option)\n\n\(usage)", status: 2)
    }
  }
  do {
    try RunAll.interference(
      modes: mode.map { [$0] } ?? WriterMode.allCases,
      points: point.map { [$0] } ?? WritePoint.allCases,
      strategies: strategy.map { [$0] } ?? ReplaceStrategy.allCases,
      contents: content.map { [$0] } ?? WriterContent.allCases,
      repetitions: repetitions, graceMs: graceMs, print: emit)
  } catch {
    fail("xmpbench interference: \(error.localizedDescription)", status: 1)
  }

case .runAll:
  var repetitions = InterferenceTrials.defaultRepetitions
  var unknownTrials = RoundtripTrials.defaultUnknownTrials
  var graceMs = InterferenceTrials.defaultGraceMs
  var keepWork = false
  while let option = rest.first {
    rest = rest.dropFirst()
    switch option {
    case "--repetitions":
      repetitions = integerOption(option, in: &rest, minimum: 1, for: subcommand)
    case "--unknown-trials":
      unknownTrials = integerOption(option, in: &rest, minimum: 1, for: subcommand)
    case "--grace-ms":
      graceMs = integerOption(option, in: &rest, minimum: 0, for: subcommand)
    case "--keep-work":
      keepWork = true
    default:
      fail("argomento sconosciuto per run-all: \(option)\n\n\(usage)", status: 2)
    }
  }
  do {
    try RunAll.run(
      repetitions: repetitions, unknownTrials: unknownTrials, graceMs: graceMs,
      keepWork: keepWork, print: emit)
  } catch {
    fail("xmpbench run-all: \(error.localizedDescription)", status: 1)
  }
}
