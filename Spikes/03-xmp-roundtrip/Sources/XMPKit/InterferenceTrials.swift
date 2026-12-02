import Foundation

// Le intrusioni nella finestra di scrittura (AC-10, AC-11), come le descrive § *Intrusioni nella
// finestra di scrittura* del piano di US-003.
//
// Una cella è modalità × punto × strategia × contenuto: 2 × 4 × 2 × 2 = 32 celle. Ogni ripetizione
// lavora in una cartella nuova con `ignoti.jpg` e `ignoti.jpg.xmp`: il banco legge il sidecar (la
// versione nota) e chiede il rating 4 con `SidecarWriter`. Al gancio del punto della cella avvia
// lo scrittore simulato `xmpwriter` come **processo separato**, con il marchio
// `<cella>#<ripetizione>`:
//
// - in modalità `non-coordinata`, e in modalità `coordinata` ai punti P1 e P4, ne attende l'uscita
//   (scadenza 10 s) prima di proseguire;
// - in modalità `coordinata` ai punti P2 e P3, dentro il blocco coordinato del banco, ne legge
//   `PRONTO`, attende `graceMs` e prosegue **senza** attenderne l'uscita, che avverrebbe solo dopo
//   il rilascio: attenderla sarebbe uno stallo. L'uscita si attende dopo il ritorno di `write`.
//
// Un intruso che non parte, che non esce entro la scadenza, che esce con stato diverso da 0 o che
// non stampa il proprio rapporto è un **errore del banco**: `fatalError` con la cella e la
// ripetizione, mai un esito. Nessuna temporizzazione casuale, nessun parallelismo.

/// Le intrusioni nella finestra di scrittura.
public enum InterferenceTrials {
  /// Il rating che il banco chiede in ogni ripetizione.
  public static let benchRating = 4
  /// Scadenza dell'uscita dell'intruso, e della sua riga `PRONTO`, in secondi.
  public static let writerTimeout: TimeInterval = 10
  /// Ripetizioni predefinite di ogni cella.
  public static let defaultRepetitions = 20
  /// Attesa predefinita dopo `PRONTO` dell'intruso coordinato a P2 e P3, in millisecondi.
  public static let defaultGraceMs = 200

  /// Il nome della cella: `<modalità>/<punto>/<strategia>/<contenuto>`, come `InterferenceCell.id`.
  public static func cellId(
    _ mode: WriterMode, _ point: WritePoint, _ strategy: ReplaceStrategy, _ content: WriterContent
  ) -> String {
    "\(mode.rawValue)/\(point.rawValue)/\(strategy.rawValue)/\(content.rawValue)"
  }

  /// Il livello di rilevamento di un esito, uno di `InterferenceRep.detectionValues`; `nil` per
  /// `malformato`, che in una ripetizione delle intrusioni è un errore del banco.
  public static func detection(_ outcome: WriteOutcome) -> String? {
    switch outcome {
    case .rebased, .conflictAtCheck: "al-controllo"
    case .interferenceAtReplace: "alla-sostituzione"
    case .interferenceAtVerify: "alla-verifica"
    case .written: "non-rilevata"
    case .malformed: nil
    }
  }

  /// Esegue le celle nell'ordine modalità, punto, strategia, contenuto, ciascuna con `repetitions`
  /// ripetizioni in sequenza, e stampa una riga `INTERFERENZA` per ripetizione.
  ///
  /// - Parameters:
  ///   - workRoot: la radice dell'area di lavoro; ogni ripetizione in
  ///     `<workRoot>/interferenza/<cella>/<n>/`.
  ///   - xmpwriter: l'eseguibile dello scrittore simulato.
  ///   - fixtures: le fixture versionate.
  /// - Throws: un errore del banco nella preparazione delle cartelle: mai un esito.
  public static func run(
    modes: [WriterMode], points: [WritePoint], strategies: [ReplaceStrategy],
    contents: [WriterContent], repetitions: Int, graceMs: Int, workRoot: URL,
    xmpwriter: URL = XMPPaths.xmpwriterExecutable, fixtures: URL = XMPPaths.fixtures,
    print: (String) -> Void = { Swift.print($0) }
  ) throws -> [InterferenceCell] {
    var cells: [InterferenceCell] = []
    for mode in modes {
      for point in points {
        for strategy in strategies {
          for content in contents {
            var cell = InterferenceCell(
              mode: mode.rawValue, point: point.rawValue, strategy: strategy.rawValue,
              content: content.rawValue, reps: [])
            for n in 1...max(repetitions, 1) {
              let directory = workRoot.appending(
                path: "interferenza/\(cellId(mode, point, strategy, content))/\(n)",
                directoryHint: .isDirectory)
              let rep = try repetition(
                n, mode: mode, point: point, strategy: strategy, content: content,
                graceMs: graceMs, directory: directory, xmpwriter: xmpwriter, fixtures: fixtures)
              print(TerminalLine.interference(cell: cell, rep: rep))
              cell.reps.append(rep)
            }
            cells.append(cell)
          }
        }
      }
    }
    return cells
  }

  /// Una ripetizione di una cella.
  static func repetition(
    _ n: Int, mode: WriterMode, point: WritePoint, strategy: ReplaceStrategy,
    content: WriterContent, graceMs: Int, directory: URL, xmpwriter: URL, fixtures: URL
  ) throws -> InterferenceRep {
    let mark = "\(cellId(mode, point, strategy, content))#\(n)"
    func benchFailure(_ message: String) -> Never {
      fatalError("errore del banco, cella \(mark): \(message)")
    }

    // Preparazione: cartella nuova, versione nota letta prima di tutto.
    let folder = directory.appending(path: "immagini", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for name in [Fixtures.ignotiImage, Fixtures.ignotiSidecar] {
      try FileManager.default.copyItem(
        at: fixtures.appending(path: name, directoryHint: .notDirectory),
        to: folder.appending(path: name, directoryHint: .notDirectory))
    }
    let image = folder.appending(path: Fixtures.ignotiImage, directoryHint: .notDirectory)
    let sidecar = SidecarNaming.sidecarURL(for: image)
    let knownDigest = Fixtures.sha256Hex(of: try Data(contentsOf: sidecar))
    let state = directory.appending(path: "stato", directoryHint: .isDirectory)

    // Lancio dell'intruso al gancio del punto della cella.
    let waitsForRelease =
      mode == .coordinata && (point == .betweenCheckAndReplace || point == .betweenReplaceAndVerify)
    var intruder: RunningProcess?
    var exited: ProcessResult?
    let hooks = WriteHooks { reached in
      guard reached == point else { return }
      let launched: RunningProcess
      do {
        launched = try SimulatedWriter.launch(
          executable: xmpwriter, target: sidecar, mode: mode, content: content, mark: mark)
      } catch {
        benchFailure("avvio di xmpwriter fallito: \(error)")
      }
      intruder = launched
      if waitsForRelease {
        guard launched.waitForLine(SimulatedWriter.readyLine, timeout: writerTimeout) else {
          let result = launched.wait(timeout: 0)
          benchFailure(
            "xmpwriter non ha stampato \(SimulatedWriter.readyLine) entro "
              + "\(Int(writerTimeout)) s: stato \(result.status), stderr \(result.stderr)")
        }
        Thread.sleep(forTimeInterval: Double(graceMs) / 1000)
      } else {
        exited = launched.wait(timeout: writerTimeout)
      }
    }
    let record = SidecarWriter.write(
      change: .setRating(benchRating), image: image, knownDigest: knownDigest,
      strategy: strategy, stateDirectory: state, hooks: hooks)

    guard let intruder else {
      benchFailure("il gancio \(point.rawValue) non è stato raggiunto (esito \(record.outcome))")
    }
    let result = exited ?? intruder.wait(timeout: writerTimeout)
    guard !result.timedOut else {
      benchFailure("xmpwriter non è uscito entro \(Int(writerTimeout)) s")
    }
    guard result.succeeded else {
      benchFailure(
        "xmpwriter è uscito con stato \(result.status): "
          + result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    let report: WriterReport
    do {
      report = try SimulatedWriter.report(fromStdout: result.stdout)
    } catch {
      benchFailure("rapporto di xmpwriter illeggibile: \(error)")
    }
    guard let detection = detection(record.outcome) else {
      benchFailure("esito \(record.outcome.rawValue): \(record.reason ?? "")")
    }
    guard let benchEnteredAt = record.enteredAt, let benchReleasedAt = record.releasedAt else {
      benchFailure("il banco non è entrato nel blocco coordinato")
    }

    // Il sidecar finale, dopo l'uscita dell'intruso.
    guard let finalData = SidecarWriter.readIfPresent(sidecar) else {
      benchFailure("sidecar finale assente")
    }
    let finalPacket: XMPPacket
    do {
      finalPacket = try XMPPacket(data: finalData)
    } catch {
      benchFailure("sidecar finale malformato: \(error.reason)")
    }
    let finalDigest = Fixtures.sha256Hex(of: finalData)
    let finalHasBenchValue =
      finalPacket.value(Judgment.ratingProperty, namespace: XMPNamespace.xmp)
      == String(benchRating)
    let finalHasWriterMark =
      finalPacket.value(SimulatedWriter.markProperty, namespace: XMPNamespace.simw) == mark
    let conflictDeclared = !record.outcome.isClean
    let silentLoss = !conflictDeclared && (!finalHasBenchValue || !finalHasWriterMark)

    // La versione precedente, recuperata dalla copia se esiste.
    var previousRecovered = "assente"
    if let backupPath = record.backupPath {
      let recovered = directory.appending(path: "recuperato.xmp", directoryHint: .notDirectory)
      try FileManager.default.copyItem(at: URL(fileURLWithPath: backupPath), to: recovered)
      previousRecovered =
        Fixtures.sha256Hex(of: try Data(contentsOf: recovered)) == record.observedDigest
        ? "recuperata" : "non-recuperata"
    }

    // La versione dell'intruso: solo `swap`, che rende ispezionabile il file uscito.
    var writerVersionPreserved: Bool?
    if strategy == .swap {
      let intruderFile = state.appending(
        path: "\(SidecarWriter.intruderDirectoryName)/\(sidecar.lastPathComponent)."
          + record.writeId,
        directoryHint: .notDirectory)
      let intruderDigest = SidecarWriter.readIfPresent(intruderFile).map(Fixtures.sha256Hex(of:))
      writerVersionPreserved =
        intruderDigest == report.writtenSha256 || finalDigest == report.writtenSha256
    }

    return InterferenceRep(
      rep: n, outcome: record.outcome.rawValue, detection: detection, writer: report,
      benchEnteredAt: benchEnteredAt, benchReleasedAt: benchReleasedAt,
      coordinationWaitObserved: waitsForRelease
        ? (report.enteredAt.map { $0 >= benchReleasedAt } ?? false) : nil,
      finalHasBenchValue: finalHasBenchValue, finalHasWriterMark: finalHasWriterMark,
      conflictDeclared: conflictDeclared, silentLoss: silentLoss,
      previousRecovered: previousRecovered, writerVersionPreserved: writerVersionPreserved,
      nextAccessDetected: record.outcome.isClean ? finalDigest != record.writtenDigest : nil)
  }
}
