import Foundation
import Testing

@testable import XMPKit

// Il banco sul binario reale `xmpbench`, con lo scrittore simulato `xmpwriter` come processo
// separato, entrambi costruiti da `swift test`. Ogni prova usa directory dei dati e delle
// esecuzioni temporanee proprie (`BenchDirectories`), mai `.data/`, `runs/` o `measurements/` del
// pacchetto, e lavora su una copia nuova delle fixture.
//
// Gli oracoli sono i fatti attesi dal piano, non ciò che il banco dichiara di sé. I controlli
// negativi dimostrano che il banco sa vedere un fallimento: l'intruso non coordinato a P2 con
// `rename` produce una perdita silenziosa, e un intruso che non parte è un errore del banco, non
// un esito. Le intrusioni misurano istanti fra processi, quindi la suite è serializzata.

@Suite(
  "Il banco xmpbench sul binario reale (AC-3, AC-4, AC-6, AC-9, AC-10, AC-11, AC-13)", .serialized,
  .timeLimit(.minutes(15)))
struct XmpbenchIntegrationTests {
  /// La scadenza di un sottocomando singolo.
  private static let timeout: TimeInterval = 120
  /// La scadenza di `run-all` ridotto.
  private static let runAllTimeout: TimeInterval = 300
  /// Le ripetizioni di ogni cella provata.
  private static let repetitions = 2

  // MARK: - Supporto

  /// Le righe di `stdout` che iniziano con `prefix`.
  private static func lines(_ stdout: String, prefix: String) -> [String] {
    stdout.split(separator: "\n").map(String.init).filter { $0.hasPrefix(prefix) }
  }

  /// Il percorso dell'unica riga `<prefix> <percorso>` di `stdout`, che deve stare in `directory`.
  private static func reportedPath(_ stdout: String, prefix: String, under directory: URL) throws
    -> URL
  {
    let found = lines(stdout, prefix: prefix + " ")
    try #require(found.count == 1, "righe \(prefix): \(found)")
    let url = URL(fileURLWithPath: String(found[0].dropFirst(prefix.count + 1)))
    #expect(
      url.deletingLastPathComponent().fileSystemPath == directory.fileSystemPath,
      "\(url.fileSystemPath) non è in \(directory.fileSystemPath)")
    return url
  }

  /// Lo SHA-256 dichiarato da `fixtures/MANIFEST.json` per `fileName`.
  private static func manifestDigest(_ fileName: String) throws -> String {
    let manifest = try verifyFixtures(at: XMPPaths.fixtures)
    return try #require(manifest.files.first { $0.path == fileName }?.sha256)
  }

  /// Il valore `chiave=valore` del campo `key` in una riga del banco.
  private static func field(_ key: String, in line: String) -> String? {
    line.split(separator: " ").first { $0.hasPrefix("\(key)=") }
      .map { String($0.dropFirst(key.count + 1)) }
  }

  /// `xmpbench judge` su `image` con `change`, nelle directory di `bench`.
  private func judge(_ image: URL, _ change: [String], _ bench: BenchDirectories) throws -> (
    status: Int32, stdout: String, stderr: String
  ) {
    try runXmpbench(
      ["judge", "--image", image.fileSystemPath] + change, env: bench.environment,
      timeout: Self.timeout)
  }

  /// L'unica riga `LETTURA` di `xmpbench read` su `image`, che deve uscire con 0.
  private func read(_ image: URL, _ bench: BenchDirectories) throws -> String {
    let result = try runXmpbench(
      ["read", "--image", image.fileSystemPath], env: bench.environment, timeout: Self.timeout)
    try #require(result.status == 0, "read \(image.lastPathComponent): \(result.stderr)")
    let found = Self.lines(result.stdout, prefix: "LETTURA \(image.lastPathComponent) ")
    try #require(found.count == 1, "stdout: \(result.stdout)")
    return found[0]
  }

  /// `xmpbench interference` con i filtri dati e `repetitions` ripetizioni, nelle directory di
  /// `bench`: controlla stato 0, una riga `INTERFERENZA` per ripetizione e il JSON parziale in
  /// `bench.runs`, e restituisce le celle del parziale.
  private func interference(
    mode: WriterMode, point: WritePoint, strategy: ReplaceStrategy?, content: WriterContent,
    _ bench: BenchDirectories
  ) throws -> [InterferenceCell] {
    var args = [
      "interference", "--mode", mode.rawValue, "--point", point.rawValue, "--content",
      content.rawValue, "--repetitions", String(Self.repetitions),
    ]
    if let strategy { args += ["--strategy", strategy.rawValue] }
    let result = try runXmpbench(args, env: bench.environment, timeout: Self.timeout)
    try #require(result.status == 0, "interference: \(result.stderr)")

    let strategies = strategy.map { [$0] } ?? ReplaceStrategy.allCases
    let printed = Self.lines(result.stdout, prefix: "INTERFERENZA ")
    #expect(printed.count == strategies.count * Self.repetitions, "stdout: \(result.stdout)")

    let url = try Self.reportedPath(result.stdout, prefix: "MISURA-PARZIALE", under: bench.runs)
    let partial = try MeasurementWriter.load(XMPPartialRun.self, from: url)
    #expect(partial.kind == RunAll.interferenceKind)
    #expect(isValidMeasurementId(partial.measurementId))
    #expect(partial.repetitions == Self.repetitions)
    #expect(partial.roundtrip.isEmpty)
    #expect(
      partial.interference.map(\.strategy) == strategies.map(\.rawValue),
      "celle: \(partial.interference.map(\.id))")
    for cell in partial.interference {
      #expect(cell.mode == mode.rawValue)
      #expect(cell.point == point.rawValue)
      #expect(cell.content == content.rawValue)
      #expect(cell.reps.map(\.rep) == Array(1...Self.repetitions), "\(cell.id)")
      for rep in cell.reps {
        #expect(rep.writer.mode == mode.rawValue, "\(cell.id) #\(rep.rep)")
        #expect(rep.writer.mark == "\(cell.id)#\(rep.rep)", "\(cell.id) #\(rep.rep)")
      }
    }
    // L'area di lavoro del parziale è rimossa.
    #expect(
      !FileManager.default.fileExists(
        atPath: bench.data.appending(path: "lavoro/\(partial.measurementId)").fileSystemPath))
    return partial.interference
  }

  // MARK: - Catena ridotta (AC-13)

  @Test("run-all ridotto: stato 0, ESITO ADR-013, misura completa e decisione ricalcolata")
  func reducedRunAll() throws {
    let bench = try BenchDirectories()
    defer { bench.remove() }

    let result = try runXmpbench(
      ["run-all", "--repetitions", String(Self.repetitions), "--unknown-trials", "3"],
      env: bench.environment, timeout: Self.runAllTimeout)
    try #require(result.status == 0, "run-all: \(result.stderr)")

    let outcomes = Self.lines(result.stdout, prefix: "ESITO ADR-013 ")
    try #require(outcomes.count == 1, "stdout: \(result.stdout)")
    let outcomeLine = outcomes[0]
    #expect(
      outcomeLine.wholeMatch(of: /ESITO ADR-013 (confermato|emendato|non-supportabile)/) != nil,
      "\(outcomeLine)")

    let url = try Self.reportedPath(result.stdout, prefix: "MISURA", under: bench.runs)
    let measurement = try MeasurementWriter.load(XMPMeasurement.self, from: url)
    #expect(isValidMeasurementId(measurement.measurementId))
    #expect(url.lastPathComponent == "\(measurement.measurementId).json")
    #expect(measurement.fixturesManifestDigest == (try Fixtures.manifestDigest()))
    #expect(measurement.repetitions == Self.repetitions)
    #expect(measurement.unknownFieldTrials == 3)

    #expect(measurement.roundtrip.count == 7)
    #expect(
      measurement.roundtrip.map(\.id).allSatisfy { $0.wholeMatch(of: /R0[1-7]-.+/) != nil },
      "\(measurement.roundtrip.map(\.id))")
    #expect(measurement.unknownFields.count == 12, "\(measurement.unknownFields.map(\.field))")
    for field in measurement.unknownFields {
      #expect(field.trials == 3, "\(field.field)")
    }
    #expect(measurement.interference.count == 32)
    #expect(Set(measurement.interference.map(\.id)).count == 32)
    for cell in measurement.interference {
      #expect(cell.reps.count == Self.repetitions, "\(cell.id)")
    }

    // AC-13: la decisione scritta è quella della regola ricalcolata, ed è quella stampata.
    let recomputed = Adr013Rule.decide(measurement)
    #expect(measurement.decision == recomputed)
    #expect(Adr013Decision.outcomeValues.contains(measurement.decision.outcome))
    #expect(outcomeLine == TerminalLine.decision(recomputed))
    #expect(
      Self.lines(result.stdout, prefix: "MOTIVO ")
        == recomputed.reasons.map(TerminalLine.reason))

    // L'area di lavoro è rimossa, e il solo file in `runs` è la misura.
    #expect(
      !FileManager.default.fileExists(
        atPath: bench.data.appending(path: "lavoro/\(measurement.measurementId)").fileSystemPath))
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: bench.runs.fileSystemPath)
        == [url.lastPathComponent])
  }

  // MARK: - Giudizio e lettura (AC-3, AC-4, AC-6, AC-9)

  @Test(
    "AC-3, AC-4: judge su foto.jpg e foto.heic, due sidecar con la stessa radice e nessun foto.xmp")
  func judgeAndReadSameStem() throws {
    let bench = try BenchDirectories()
    defer { bench.remove() }
    let folder = try fixtureCopy()
    defer { try? FileManager.default.removeItem(at: folder) }
    let jpeg = folder.appending(path: Fixtures.fotoJPEG, directoryHint: .notDirectory)
    let heic = folder.appending(path: Fixtures.fotoHEIC, directoryHint: .notDirectory)

    for (image, rating) in [(jpeg, 2), (heic, 4)] {
      let result = try judge(image, ["--rating", String(rating)], bench)
      #expect(result.status == 0, "judge \(image.lastPathComponent): \(result.stderr)")
      let judged = Self.lines(result.stdout, prefix: "GIUDIZIO \(image.lastPathComponent) ")
      #expect(judged.count == 1, "stdout: \(result.stdout)")
      #expect(judged.first.flatMap { Self.field("esito", in: $0) } == "scritto", "\(judged)")
      #expect(
        judged.first.flatMap { Self.field("sidecar", in: $0) } == "\(image.lastPathComponent).xmp",
        "\(judged)")
    }

    let jpegLine = try read(jpeg, bench)
    let heicLine = try read(heic, bench)
    #expect(Self.field("rating", in: jpegLine) == "2", "\(jpegLine)")
    #expect(Self.field("rating", in: heicLine) == "4", "\(heicLine)")

    let jpegSidecar = SidecarNaming.sidecarURL(for: jpeg)
    let heicSidecar = SidecarNaming.sidecarURL(for: heic)
    #expect(jpegSidecar.lastPathComponent == "foto.jpg.xmp")
    #expect(heicSidecar.lastPathComponent == "foto.heic.xmp")
    #expect(
      try Fixtures.sha256Hex(ofFileAt: jpegSidecar) != Fixtures.sha256Hex(ofFileAt: heicSidecar))
    #expect(
      !FileManager.default.fileExists(
        atPath: folder.appending(path: "foto.xmp", directoryHint: .notDirectory).fileSystemPath))
    for image in [jpeg, heic] {
      #expect(
        try Fixtures.sha256Hex(ofFileAt: image) == Self.manifestDigest(image.lastPathComponent),
        "\(image.lastPathComponent) è cambiata")
    }
  }

  @Test("AC-6: scarto e rimozione come due processi distinti ripristinano l'etichetta Red")
  func rejectAndUnrejectInSeparateProcesses() throws {
    let bench = try BenchDirectories()
    defer { bench.remove() }
    let folder = try fixtureCopy()
    defer { try? FileManager.default.removeItem(at: folder) }
    let image = folder.appending(path: Fixtures.rossoImage, directoryHint: .notDirectory)

    let first = try judge(image, ["--reject", "on"], bench)
    try #require(first.status == 0, "judge --reject on: \(first.stderr)")
    let afterFirst = try read(image, bench)
    #expect(Self.field("etichetta", in: afterFirst) == "Reject", "\(afterFirst)")
    #expect(Self.field("etichetta-precedente", in: afterFirst) == "Red", "\(afterFirst)")
    #expect(Self.field("scarto", in: afterFirst) == "si", "\(afterFirst)")

    let second = try judge(image, ["--reject", "off"], bench)
    try #require(second.status == 0, "judge --reject off: \(second.stderr)")
    let afterSecond = try read(image, bench)
    #expect(Self.field("etichetta", in: afterSecond) == "Red", "\(afterSecond)")
    #expect(Self.field("etichetta-precedente", in: afterSecond) == "assente", "\(afterSecond)")
    #expect(Self.field("rating", in: afterSecond) == "2", "\(afterSecond)")
    #expect(Self.field("scarto", in: afterSecond) == "no", "\(afterSecond)")

    // Due invocazioni, due processi: i pid delle righe GIUDIZIO sono diversi.
    let pids = [first.stdout, second.stdout].map { stdout in
      Self.lines(stdout, prefix: "GIUDIZIO ").first.flatMap { Self.field("pid", in: $0) }
    }
    #expect(pids.allSatisfy { $0 != nil }, "\(pids)")
    #expect(pids[0] != pids[1], "\(pids)")
    #expect(
      try Fixtures.sha256Hex(ofFileAt: image) == Self.manifestDigest(Fixtures.rossoImage))
  }

  @Test("AC-9: judge su rotto.jpg esce con 4, stampa MALFORMATO e non tocca il sidecar")
  func malformedSidecarIsNotRewritten() throws {
    let bench = try BenchDirectories()
    defer { bench.remove() }
    let folder = try fixtureCopy()
    defer { try? FileManager.default.removeItem(at: folder) }
    let image = folder.appending(path: Fixtures.rottoImage, directoryHint: .notDirectory)
    let before = try FileManager.default.contentsOfDirectory(atPath: folder.fileSystemPath).sorted()

    let result = try judge(image, ["--rating", "3"], bench)
    #expect(result.status == 4, "stderr: \(result.stderr)")
    let malformed = Self.lines(result.stdout, prefix: "MALFORMATO \(Fixtures.rottoSidecar) ")
    #expect(malformed.count == 1, "stdout: \(result.stdout)")
    #expect(malformed.first?.contains(" motivo=\"") == true, "\(malformed)")
    #expect(malformed.first?.hasSuffix(" riscritto=no") == true, "\(malformed)")
    #expect(!result.stdout.contains("GIUDIZIO"))

    let sidecar = folder.appending(path: Fixtures.rottoSidecar, directoryHint: .notDirectory)
    #expect(
      try Fixtures.sha256Hex(ofFileAt: sidecar) == Self.manifestDigest(Fixtures.rottoSidecar))
    #expect(
      try Fixtures.sha256Hex(ofFileAt: image) == Self.manifestDigest(Fixtures.rottoImage))
    // Nessun temporaneo e nessuna copia nella cartella dell'immagine.
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: folder.fileSystemPath).sorted() == before)
  }

  // MARK: - Intrusioni non coordinate (AC-11)

  @Test("AC-11, controllo negativo: non coordinato a P2 con rename è una perdita silenziosa")
  func uncoordinatedRenameAtP2IsSilentLoss() throws {
    let bench = try BenchDirectories()
    defer { bench.remove() }
    let cells = try interference(
      mode: .nonCoordinata, point: .betweenCheckAndReplace, strategy: .rename,
      content: .conserva, bench)
    for cell in cells {
      for rep in cell.reps {
        let label = "\(cell.id) #\(rep.rep)"
        #expect(rep.outcome == WriteOutcome.written.rawValue, "\(label)")
        #expect(rep.detection == "non-rilevata", "\(label)")
        #expect(rep.silentLoss, "\(label)")
        #expect(!rep.conflictDeclared, "\(label)")
        #expect(!rep.finalHasWriterMark, "\(label)")
        #expect(rep.finalHasBenchValue, "\(label)")
        #expect(rep.previousRecovered == "assente", "\(label)")
      }
    }
  }

  @Test(
    "AC-11, rilevamento: swap a P2 rileva alla sostituzione, la verifica a P3 rileva con rename")
  func uncoordinatedIsDetectedBySwapAndVerify() throws {
    let bench = try BenchDirectories()
    defer { bench.remove() }

    let swapCells = try interference(
      mode: .nonCoordinata, point: .betweenCheckAndReplace, strategy: .swap, content: .conserva,
      bench)
    for cell in swapCells {
      for rep in cell.reps {
        let label = "\(cell.id) #\(rep.rep)"
        #expect(rep.outcome == WriteOutcome.interferenceAtReplace.rawValue, "\(label)")
        #expect(rep.detection == "alla-sostituzione", "\(label)")
        #expect(rep.conflictDeclared, "\(label)")
        #expect(!rep.silentLoss, "\(label)")
        #expect(rep.writerVersionPreserved == true, "\(label)")
        #expect(rep.previousRecovered == "recuperata", "\(label)")
      }
    }

    let verifyCells = try interference(
      mode: .nonCoordinata, point: .betweenReplaceAndVerify, strategy: .rename,
      content: .conserva, bench)
    for cell in verifyCells {
      for rep in cell.reps {
        let label = "\(cell.id) #\(rep.rep)"
        #expect(rep.outcome == WriteOutcome.interferenceAtVerify.rawValue, "\(label)")
        #expect(rep.detection == "alla-verifica", "\(label)")
        #expect(rep.conflictDeclared, "\(label)")
        #expect(!rep.silentLoss, "\(label)")
      }
    }
  }

  @Test("AC-11, P4: dopo la verifica la scrittura non rileva, l'accesso successivo sì")
  func uncoordinatedAtP4IsDetectedOnNextAccess() throws {
    let bench = try BenchDirectories()
    defer { bench.remove() }
    let cells = try interference(
      mode: .nonCoordinata, point: .afterVerify, strategy: .rename, content: .cieco, bench)
    for cell in cells {
      for rep in cell.reps {
        let label = "\(cell.id) #\(rep.rep)"
        #expect(rep.detection == "non-rilevata", "\(label)")
        #expect(rep.nextAccessDetected == true, "\(label)")
      }
    }
  }

  // MARK: - Intrusioni coordinate (AC-10)

  @Test("AC-10: coordinato a P2 attende il rilascio, nessun conflitto e nessun valore perso")
  func coordinatedAtP2WaitsAndKeepsBothValues() throws {
    let bench = try BenchDirectories()
    defer { bench.remove() }
    let cells = try interference(
      mode: .coordinata, point: .betweenCheckAndReplace, strategy: nil, content: .conserva, bench)
    #expect(cells.count == ReplaceStrategy.allCases.count)
    #expect(cells.flatMap(\.reps).count == ReplaceStrategy.allCases.count * Self.repetitions)
    for cell in cells {
      for rep in cell.reps {
        let label = "\(cell.id) #\(rep.rep)"
        #expect(rep.coordinationWaitObserved == true, "\(label)")
        #expect(!rep.conflictDeclared, "\(label)")
        #expect(rep.finalHasBenchValue, "\(label)")
        #expect(rep.finalHasWriterMark, "\(label)")
        #expect(!rep.silentLoss, "\(label)")
        let enteredAt = try #require(rep.writer.enteredAt, "\(label)")
        #expect(enteredAt >= rep.benchReleasedAt, "\(label)")
      }
    }
  }

  // MARK: - Errore del banco

  @Test(
    "un intruso che non parte è un errore del banco: stato diverso da 0, cella nominata, nessun JSON"
  )
  func missingWriterIsBenchError() throws {
    let bench = try BenchDirectories()
    defer { bench.remove() }
    var env = bench.environment
    env[XMPPaths.xmpwriterVariable] = "/percorso/inesistente"
    let mode = WriterMode.nonCoordinata
    let point = WritePoint.betweenCheckAndReplace

    let result = try runXmpbench(
      [
        "interference", "--mode", mode.rawValue, "--point", point.rawValue, "--strategy",
        ReplaceStrategy.rename.rawValue, "--content", WriterContent.conserva.rawValue,
        "--repetitions", String(Self.repetitions),
      ], env: env, timeout: Self.timeout)

    #expect(result.status != 0)
    let cell = InterferenceTrials.cellId(mode, point, .rename, .conserva)
    #expect(result.stderr.contains("errore del banco"), "stderr: \(result.stderr)")
    #expect(result.stderr.contains("cella \(cell)#1"), "stderr: \(result.stderr)")
    #expect(Self.lines(result.stdout, prefix: "INTERFERENZA ").isEmpty, "\(result.stdout)")
    #expect(!result.stdout.contains("MISURA"), "\(result.stdout)")
    #expect(try FileManager.default.contentsOfDirectory(atPath: bench.runs.fileSystemPath).isEmpty)
  }
}
