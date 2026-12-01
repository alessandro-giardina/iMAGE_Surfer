import Foundation
import Testing

@testable import ProbeKit

/// Integrazione sul binario `fsbench` reale.
///
/// Ogni test esegue `.build/debug/fsbench` come processo figlio, con una directory dati `D` e una
/// delle esecuzioni `R` temporanee sotto `.data/tests/`, e due immagini di prova montate **senza**
/// `--nobrowse` al posto del disco USB: APFS `SPIKE02APFS` ed ExFAT `SPIKE02EXFA`. Le immagini
/// valgono come classi esterne solo con `FSBENCH_TEST_ALLOW_VIRTUAL=1`, e si espellono in un
/// `defer`.
///
/// Gli oracoli sono i fatti già osservati in baseline, non ciò che lo strumento dichiara di sé: un
/// difetto dello strumento fa fallire il test invece di produrre un esito plausibile. I controlli
/// negativi dimostrano che le guardie possono rifiutare.
@Suite("Integrazione sul binario fsbench reale", .serialized, .timeLimit(.minutes(15)))
struct FsbenchIntegrationTests {
  /// Le tre classi configurate dai test: il volume interno e le due immagini.
  static let configuredClasses: Set<String> = [
    VolumeClass.apfsLocal.rawValue, VolumeClass.externalAPFS.rawValue,
    VolumeClass.externalExFAT.rawValue,
  ]

  @Test(
    "catena configure, check-volumes, prove e combine sul binario, con gli oracoli della baseline")
  func chainReproducesBaseline() throws {
    let bench = try IntegrationBench()
    defer { bench.close() }

    // Configurazione (AC-1).
    let local = try bench.fsbench(["configure", "apfs-local"])
    try #require(local.status == 0, "configure apfs-local: \(local.stderr)")
    #expect(local.stdout.contains("CONFIGURATO apfs-local \(bench.localRoot.fileSystemPath)"))
    let external = try bench.configureExternal()
    try #require(external.status == 0, "configure external: \(external.stderr)")
    #expect(
      external.stderr.contains("accettata solo per \(VolumeGuard.allowVirtualVariable)=1"),
      "l'eccezione dei test non è dichiarata: \(external.stderr)")

    let check = try bench.fsbench(["check-volumes"])
    #expect(check.status == 0, "check-volumes: \(check.stdout)\(check.stderr)")
    let volumes = Self.lines(check.stdout, prefix: "VOLUME ")
    #expect(volumes.count == 3, "\(volumes)")
    for volumeClass in Self.configuredClasses {
      let line = volumes.first { $0.hasPrefix("VOLUME \(volumeClass) presente ") }
      #expect(line?.hasSuffix(" guardia=ok") == true, "\(volumeClass): \(line ?? "assente")")
    }
    let exfatVolume = volumes.first { $0.hasPrefix("VOLUME external-exfat ") } ?? ""
    #expect(exfatVolume.contains(" formato=exfat "), "\(exfatVolume)")
    #expect(exfatVolume.contains(" idPersistenti=no "), "\(exfatVolume)")
    let apfsVolume = volumes.first { $0.hasPrefix("VOLUME external-apfs ") } ?? ""
    #expect(apfsVolume.contains(" formato=apfs "), "\(apfsVolume)")
    // Senza `--nobrowse` l'archivio FSEvents del volume esiste (sonda della baseline).
    #expect(!apfsVolume.contains(" archivioFSEvents=assente "), "\(apfsVolume)")

    // Primitive: ExFAT (AC-2, AC-7). `fileId` non si asserisce: su macOS 27.2
    // `fileIdentifierKey` vale `st_ino` anche dove `volumeSupportsPersistentIDs` è falso.
    let exfatIdentity = try bench.fsbench([
      "identity", "--class", "external-exfat", "--repetitions", "1",
    ])
    #expect(exfatIdentity.status == 0, "identity external-exfat: \(exfatIdentity.stderr)")
    let exfatRename = Self.lines(exfatIdentity.stdout, prefix: "PROVA external-exfat A1-rename ")
    #expect(exfatRename.count == 1, "\(exfatIdentity.stdout)")
    for line in exfatRename {
      #expect(line.contains(" documentId=non-disponibile"), "\(line)")
    }
    #expect(Self.partialPath(exfatIdentity.stdout, under: bench.runs) != nil)

    // Primitive: APFS locale (AC-2, AC-7).
    let localIdentity = try bench.fsbench([
      "identity", "--class", "apfs-local", "--repetitions", "1",
    ])
    #expect(localIdentity.status == 0, "identity apfs-local: \(localIdentity.stderr)")
    let localRename = Self.lines(localIdentity.stdout, prefix: "PROVA apfs-local A1-rename ")
    #expect(localRename.count == 1, "\(localIdentity.stdout)")
    for line in localRename {
      #expect(line.contains(" fileId=sopravvive documentId=sopravvive "), "\(line)")
    }
    let localRemount = Self.lines(
      localIdentity.stdout, prefix: "PROVA apfs-local A4-unmount-remount ")
    #expect(localRemount.count == 1, "\(localIdentity.stdout)")
    for line in localRemount {
      #expect(line.contains("=non-applicabile"), "\(line)")
    }

    // Matrice di FR-054 sul volume interno (AC-6).
    let matrix = try bench.fsbench(["matrix", "--class", "apfs-local", "--repetitions", "1"])
    #expect(matrix.status == 0, "matrix apfs-local: \(matrix.stderr)")
    let safeSave = Self.lines(matrix.stdout, prefix: "PROVA apfs-local M04a-ext-safe-save-cocoa ")
    #expect(safeSave.count == 1, "\(matrix.stdout)")
    for line in safeSave {
      #expect(line.contains(" documentId=sopravvive "), "\(line)")
      #expect(line.contains(" fileId=perso "), "\(line)")
    }
    let copy = Self.lines(matrix.stdout, prefix: "PROVA apfs-local M05-ext-copy-pair ")
    #expect(copy.count == 1, "\(matrix.stdout)")
    for line in copy {
      #expect(line.hasSuffix(" copiaDistinta=sì"), "\(line)")
    }

    // Eventi: ciclo di smontaggio e rimontaggio sull'immagine APFS (AC-3).
    let externalEvents = try bench.fsbench([
      "events", "--class", "external-apfs", "--repetitions", "1",
    ])
    #expect(externalEvents.status == 0, "events external-apfs: \(externalEvents.stderr)")
    #expect(
      externalEvents.stdout.contains("PROVA external-apfs E04-unmount-remount #1 "),
      "\(externalEvents.stdout)")
    #expect(
      try IntegrationBench.isMounted(bench.apfs.mountPoint),
      "il volume di prova non è di nuovo montato dopo il ciclo")
    #expect(VolumeInspector.isReadableDirectory(bench.apfsRoot.fileSystemPath))

    let localEvents = try bench.fsbench([
      "events", "--class", "apfs-local", "--repetitions", "1",
    ])
    #expect(localEvents.status == 0, "events apfs-local: \(localEvents.stderr)")
    #expect(
      localEvents.stdout.contains("PROVA apfs-local E01-local-write #1 consegnato=sì "),
      "\(localEvents.stdout)")

    // Enumerazione (AC-4). La prova si chiama `enumeration`, non `E-enum` come nel piano.
    let enumeration = try bench.fsbench([
      "enumeration", "--class", "apfs-local", "--repetitions", "1",
    ])
    #expect(enumeration.status == 0, "enumeration apfs-local: \(enumeration.stderr)")
    #expect(
      enumeration.stdout.contains("PROVA apfs-local enumeration #1 file=1000 "),
      "\(enumeration.stdout)")

    // Combinazione (AC-4, AC-6).
    let partials = try FileManager.default.contentsOfDirectory(
      at: bench.runs, includingPropertiesForKeys: nil
    ).filter { $0.pathExtension == "json" }.map(\.fileSystemPath).sorted()
    #expect(partials.count == 6, "parziali in R: \(partials)")
    let output = bench.runs.appending(path: "m.json", directoryHint: .notDirectory)
    let combine = try bench.fsbench(["combine"] + partials + ["--out", output.fileSystemPath])
    #expect(combine.status == 0, "combine: \(combine.stdout)\(combine.stderr)")
    #expect(combine.stdout.contains("MISURA \(output.fileSystemPath)\n"), "\(combine.stdout)")
    #expect(!combine.stdout.contains("MISURA NON VALIDA"), "\(combine.stdout)")

    let measurement = try MeasurementWriter.load(ProbeKit.Measurement.self, from: output)
    #expect(measurement.testOnly)
    #expect(Set(measurement.mechanisms.map(\.volumeClass)) == Self.configuredClasses)
    #expect(!measurement.adoptedCombination.isEmpty)
    // Le candidate sono le sole primitive per file (decisione del 2026-11-29): una combinazione
    // con `volumeUuid` è un difetto.
    #expect(!measurement.adoptedCombination.contains(Primitive.volumeUuid.rawValue))
    #expect(
      Set(measurement.adoptedCombination).isSubset(
        of: IdentityCombination.candidates.map(\.rawValue)),
      "\(measurement.adoptedCombination)")
    #expect(
      combine.stdout.contains(
        "COMBINAZIONE " + measurement.adoptedCombination.joined(separator: ",") + "\n"),
      "\(combine.stdout)")
    #expect(measurement.invalid.isEmpty, "\(measurement.invalid)")

    // `non-disponibile` e `non-applicabile` arrivano fino alla misura (AC-7).
    let exfatDocument = measurement.identity.first {
      $0.volumeClass == "external-exfat" && $0.scenario == .rename && $0.primitive == .documentId
    }
    #expect(exfatDocument?.verdicts.map(\.outcome) == [.nonDisponibile])
    let localRemountCells = measurement.identity.filter {
      $0.volumeClass == "apfs-local" && $0.scenario == .unmountRemount
    }
    #expect(localRemountCells.count == Primitive.allCases.count)
    #expect(
      localRemountCells.allSatisfy { $0.verdicts.allSatisfy { $0.outcome == .nonApplicabile } })
  }

  @Test("senza FSBENCH_TEST_ALLOW_VIRTUAL la guardia rifiuta un'immagine disco come esterno")
  func guardRefusesVirtualExternal() throws {
    let bench = try IntegrationBench()
    defer { bench.close() }

    let refused = try bench.configureExternal(allowVirtual: false)

    #expect(refused.status == 1, "\(refused.stdout)\(refused.stderr)")
    #expect(refused.stderr.contains("Disk Image"), "\(refused.stderr)")
    #expect(!refused.stdout.contains("CONFIGURATO"), "\(refused.stdout)")
    #expect(
      !FileManager.default.fileExists(
        atPath: bench.data.appending(path: "volumes.json").fileSystemPath),
      "volumes.json scritto nonostante il rifiuto")
    #expect(!FileManager.default.fileExists(atPath: bench.apfsRoot.fileSystemPath))
    #expect(!FileManager.default.fileExists(atPath: bench.exfatRoot.fileSystemPath))
  }

  @Test("erase-history senza --consenti-cancellazione esce con 2 e lascia intatto il volume")
  func eraseHistoryRequiresConsent() throws {
    let bench = try IntegrationBench()
    defer { bench.close() }
    let external = try bench.configureExternal()
    try #require(external.status == 0, "configure external: \(external.stderr)")
    let sentinel = bench.apfsRoot.appending(path: "sentinella.txt", directoryHint: .notDirectory)
    try Data("da conservare\n".utf8).write(to: sentinel)

    let refused = try bench.fsbench(["erase-history", "--class", "external-apfs"])

    #expect(refused.status == 2, "\(refused.stdout)\(refused.stderr)")
    #expect(refused.stderr.contains("Nessuna azione eseguita"), "\(refused.stderr)")
    #expect(try IntegrationBench.isMounted(bench.apfs.mountPoint))
    #expect(VolumeInspector.isReadableDirectory(bench.apfsRoot.fileSystemPath))
    #expect(try Data(contentsOf: sentinel) == Data("da conservare\n".utf8))
  }

  @Test("teardown --all rimuove le radici spike02 e non tocca un file accanto alla radice")
  func teardownRemovesOnlyRoots() throws {
    let bench = try IntegrationBench()
    defer { bench.close() }
    let local = try bench.fsbench(["configure", "apfs-local"])
    try #require(local.status == 0, "configure apfs-local: \(local.stderr)")
    let external = try bench.configureExternal()
    try #require(external.status == 0, "configure external: \(external.stderr)")

    let roots = [bench.localRoot, bench.apfsRoot, bench.exfatRoot]
    var sentinels: [URL] = []
    for root in roots {
      try Data("dentro la radice\n".utf8).write(
        to: root.appending(path: "prova.txt", directoryHint: .notDirectory))
      let beside = root.deletingLastPathComponent().appending(
        path: "sentinella-teardown.txt", directoryHint: .notDirectory)
      try Data("accanto alla radice\n".utf8).write(to: beside)
      sentinels.append(beside)
    }

    let teardown = try bench.fsbench(["teardown", "--all"])

    #expect(teardown.status == 0, "\(teardown.stdout)\(teardown.stderr)")
    for root in roots {
      #expect(!FileManager.default.fileExists(atPath: root.fileSystemPath), "\(root)")
    }
    #expect(Self.lines(teardown.stdout, prefix: "RIMOSSO ").count == 3, "\(teardown.stdout)")
    for sentinel in sentinels {
      #expect(
        (try? Data(contentsOf: sentinel)) == Data("accanto alla radice\n".utf8), "\(sentinel)")
    }
    #expect(try IntegrationBench.isMounted(bench.apfs.mountPoint))
    #expect(try IntegrationBench.isMounted(bench.exfat.mountPoint))
  }

  // MARK: - Supporto

  /// Le righe di `output` che iniziano con `prefix`.
  static func lines(_ output: String, prefix: String) -> [String] {
    output.split(separator: "\n").map(String.init).filter { $0.hasPrefix(prefix) }
  }

  /// Il percorso della riga `MISURA-PARZIALE`, se sta sotto `runs`.
  static func partialPath(_ output: String, under runs: URL) -> String? {
    lines(output, prefix: "MISURA-PARZIALE ").first
      .map { String($0.dropFirst("MISURA-PARZIALE ".count)) }
      .flatMap { $0.hasPrefix(runs.fileSystemPath + "/") ? $0 : nil }
  }
}

/// La scena di un test sul binario: `D` e `R` sotto `.data/tests/fsbench-<UUID>/`, e le due
/// immagini di prova montate. `close()` va chiamato in un `defer`: espelle le immagini, verifica
/// che nessuna resti montata e rimuove le directory.
private struct IntegrationBench {
  let directory: URL
  /// `D`, passata al figlio come `FSBENCH_DATA_DIR`.
  let data: URL
  /// `R`, passata al figlio come `FSBENCH_RUNS_DIR`.
  let runs: URL
  let apfs: TestImage
  let exfat: TestImage

  init() throws {
    directory = ProbePaths.packageRoot.appending(
      path: ".data/tests/fsbench-\(UUID().uuidString)", directoryHint: .isDirectory)
    data = directory.appending(path: "data", directoryHint: .isDirectory)
    runs = directory.appending(path: "runs", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: runs, withIntermediateDirectories: true)
    try #require(
      FileManager.default.isExecutableFile(atPath: fsbenchBinary.fileSystemPath),
      "binario assente: \(fsbenchBinary.fileSystemPath)")
    let apfsName = try #require(VolumeClass.externalAPFS.expectedVolumeName)
    let exfatName = try #require(VolumeClass.externalExFAT.expectedVolumeName)
    apfs = try TestImage.make(format: .apfs, volumeName: apfsName, suite: "fsbench-apfs")
    do {
      exfat = try TestImage.make(format: .exfat, volumeName: exfatName, suite: "fsbench-exfat")
    } catch {
      apfs.eject()
      throw error
    }
  }

  /// `<D>/local/spike02`.
  var localRoot: URL {
    data.appending(path: "local/\(VolumeClass.apfsLocal.rootName)", directoryHint: .isDirectory)
  }

  var apfsRoot: URL {
    apfs.mountPoint.appending(
      path: VolumeClass.externalAPFS.rootName, directoryHint: .isDirectory)
  }

  var exfatRoot: URL {
    exfat.mountPoint.appending(
      path: VolumeClass.externalExFAT.rootName, directoryHint: .isDirectory)
  }

  /// Esegue il binario con `D`, `R` e, se `allowVirtual`, `FSBENCH_TEST_ALLOW_VIRTUAL=1`.
  func fsbench(_ arguments: [String], allowVirtual: Bool = true) throws -> (
    status: Int32, stdout: String, stderr: String
  ) {
    var env = [
      ProbePaths.dataDirectoryVariable: data.fileSystemPath,
      ProbePaths.runsVariable: runs.fileSystemPath,
    ]
    if allowVirtual { env[VolumeGuard.allowVirtualVariable] = "1" }
    return try runFsbench(arguments, env: env)
  }

  /// `configure external --apfs <mnt APFS> --exfat <mnt ExFAT>`.
  func configureExternal(allowVirtual: Bool = true) throws -> (
    status: Int32, stdout: String, stderr: String
  ) {
    try fsbench(
      [
        "configure", "external", "--apfs", apfs.mountPoint.fileSystemPath, "--exfat",
        exfat.mountPoint.fileSystemPath,
      ], allowVirtual: allowVirtual)
  }

  /// Vero se la tabella di `mount` ha un volume montato su `mountPoint`.
  static func isMounted(_ mountPoint: URL) throws -> Bool {
    let table = try ProcessRunner.runChecked("/sbin/mount", [], timeout: 30)
    let path = VolumeGuard.canonicalPath(mountPoint.fileSystemPath)
    return table.contains(" on \(path) (")
  }

  /// Espelle le immagini, verifica che non restino agganciate né montate e rimuove `D` e `R`.
  func close() {
    for image in [apfs, exfat] {
      image.eject()
      #expect(!image.isAttached, "\(image.wholeDisk) ancora agganciato")
      #expect((try? Self.isMounted(image.mountPoint)) == false, "\(image.mountPoint) montato")
    }
    try? FileManager.default.removeItem(at: directory)
  }
}
