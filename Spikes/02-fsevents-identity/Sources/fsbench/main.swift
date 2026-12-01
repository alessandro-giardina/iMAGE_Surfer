import Foundation
import ProbeKit

let usage = """
  uso: fsbench <sottocomando> [opzioni]

  Sottocomandi:
    make-fixtures [--force]   genera IMG_0001.jpg, IMG_0001.xmp e MANIFEST.json in fixtures/;
                              senza --force rifiuta di sovrascrivere
    verify-fixtures           confronta le fixture con MANIFEST.json: esce con 0 se coincidono,
                              con 1 nominando il primo file divergente
    configure apfs-local      radice <dati>/local/spike02
    configure external [--apfs <punto>] [--exfat <punto>]
                              radici <punto>/spike02 sui volumi SPIKE02APFS e SPIKE02EXFA
    configure sync-gdrive --my-drive <percorso di My Drive>
                              radice <My Drive>/iMAGE-Surfer-Spike02
    configure network-smb --share-dir <dir> --url smb://<utente>@127.0.0.1/<condivisione>
                              radice <dati>/mnt-smb/spike02, cartella condivisa <dir>
    check-volumes             una riga VOLUME per classe configurata: esce con 0 se tutte sono
                              presenti e con guardia ok, altrimenti con 1
    mount-smb                 monta la condivisione SMB su <dati>/mnt-smb
    unmount-smb               smonta la condivisione SMB
    teardown [--class <c>|--all]
                              rimuove solo le radici di prova, dopo la guardia (Drive: nel
                              cestino di Drive), e smonta SMB; mai partizioni
    identity --class <c> [--repetitions N]
                              scenari A1-A4 sulle cinque primitive di identità (predefinito
                              N=5): una riga PROVA per ripetizione, poi MISURA-PARZIALE <file>
    matrix --class <c> [--repetitions N]
                              prove M01-M10 della matrice di FR-054 (predefinito N=5): una riga
                              PROVA per ripetizione, poi MISURA-PARZIALE <file>
    events --class <c> [--repetitions N]
                              prove E01-E07 sugli eventi FSEvents (predefinito N=5, E06 al
                              più 3): una riga PROVA per ripetizione, poi MISURA-PARZIALE <file>
    remote-change --class sync-gdrive [--repetitions N]
                              manuale: rinomina nel sito web di Google Drive (E03, predefinito
                              N=3); le righe AZIONE dicono che cosa fare
    unplug-cycle --class external-apfs|external-exfat [--repetitions N]
                              manuale: estrazione del disco USB senza espulsione e
                              ricollegamento (E04 e A5, predefinito N=3)
    erase-history --class external-apfs|external-exfat --consenti-cancellazione
                              manuale e DISTRUTTIVA: cancella la partizione della classe con
                              diskutil eraseVolume, dopo la guardia, e riproduce la cronologia
                              (E06-H2); senza --consenti-cancellazione esce con 2 senza agire
    dataless prepare --class sync-gdrive|network-smb
                              24 JPEG di rumore in dataless/ (SMB: dal lato del server); su Drive
                              attende il caricamento e libera il contenuto (API o Finder)
    dataless run --class sync-gdrive|network-smb
                              operazioni O0-O6 con l'oracolo di trasferimento (Drive anche con la
                              materializzazione spenta) e i segnali di distinguibilità; su Drive
                              richiede un prepare già fatto. MISURA-PARZIALE <file>
    enumeration --class <c> [--repetitions N]
                              costo di enumerazione di 1.000 file (predefinito N=5): p50 e p95
    combine <file>… [--out <percorso>]
                              unisce i parziali in una misura (predefinita
                              runs/fsprobe-<UTC>-<8 hex>.json) con livelli, combinazione e
                              meccanismi: MISURA <percorso>; se non valida MISURA NON VALIDA ed
                              esce con 1
    run-all [--repetitions N] tutte le prove automatiche sulle classi configurate, nell'ordine
                              apfs-local, external-apfs, external-exfat, network-smb,
                              sync-gdrive: RIEPILOGO o SALTATA per classe; esce con 1 se una
                              classe configurata fallisce
    external-op <op> <percorsi>
                              esegue un'operazione «di un'altra applicazione»: rename, move,
                              copy, move-cross (<src> <dst>); safe-save-cocoa, safe-save-posix,
                              modify-in-place, delete (<path>). Esce con 0, o con 1 e il motivo

  Variabili d'ambiente:
    FSBENCH_DATA_DIR          sostituisce la directory dei dati (predefinita: .data/)
    FSBENCH_RUNS_DIR          sostituisce la directory delle esecuzioni (predefinita: runs/)
    FSBENCH_TEST_ALLOW_VIRTUAL=1
                              solo test: accetta un'immagine disco come volume esterno, e la
                              misura diventa testOnly (non versionabile)
    SPIKE02_SMB_PASSWORD      password SMB; se assente si chiede al terminale

  Banco del cancello n°2 (US-002, ADR-011, ADR-012, FR-054).
  """

func fail(_ message: String, status: Int32) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(status)
}

enum Subcommand: String, CaseIterable {
  case makeFixtures = "make-fixtures"
  case verifyFixtures = "verify-fixtures"
  case configure
  case checkVolumes = "check-volumes"
  case mountSMB = "mount-smb"
  case unmountSMB = "unmount-smb"
  case teardown
  case identity
  case matrix
  case events
  case remoteChange = "remote-change"
  case unplugCycle = "unplug-cycle"
  case eraseHistory = "erase-history"
  case externalOp = "external-op"
  case dataless
  case enumeration
  case combine
  case runAll = "run-all"
}

/// Rifiuta ogni argomento residuo di un sottocomando che non ne accetta.
func rejectArguments(_ arguments: ArraySlice<String>, for subcommand: Subcommand) {
  if let argument = arguments.first {
    fail("argomento sconosciuto per \(subcommand.rawValue): \(argument)\n\n\(usage)", status: 2)
  }
}

/// Legge le opzioni `--nome valore` di un sottocomando, ammettendo solo i nomi in `allowed`.
func parseOptions(
  _ arguments: ArraySlice<String>, allowed: Set<String>, for subcommand: Subcommand
) -> [String: String] {
  var options: [String: String] = [:]
  var remaining = arguments
  while let option = remaining.first {
    guard allowed.contains(option), remaining.count >= 2 else {
      fail("argomento non valido per \(subcommand.rawValue): \(option)\n\n\(usage)", status: 2)
    }
    options[option] = remaining.dropFirst().first
    remaining = remaining.dropFirst(2)
  }
  return options
}

/// La configurazione delle classi, oppure l'uscita con 1.
func loadVolumeConfig(for subcommand: Subcommand) -> VolumeConfig {
  do {
    return try VolumeConfig.load()
  } catch {
    fail(
      "fsbench \(subcommand.rawValue): \(ProbePaths.volumesConfig.fileSystemPath) illeggibile: "
        + error.localizedDescription, status: 1)
  }
}

/// Il più vicino antenato esistente di `url` (o `url` stesso): ciò che si ispeziona prima che la
/// radice esista.
func nearestExistingAncestor(_ url: URL) -> URL {
  var current = url.standardizedFileURL
  while current.fileSystemPath != "/",
    !FileManager.default.fileExists(atPath: current.fileSystemPath)
  {
    current = current.deletingLastPathComponent()
  }
  return current
}

/// `configure <classe> …`: controlla la guardia, crea la radice, salva `volumes.json` e stampa
/// `CONFIGURATO <classe> <radice>` per ogni classe; un rifiuto esce con 1 e il motivo.
func configure(_ arguments: ArraySlice<String>) {
  guard let target = arguments.first else {
    fail("configure: manca la classe\n\n\(usage)", status: 2)
  }
  let options = arguments.dropFirst()
  var candidates: [(ClassConfig, URL)] = []
  switch target {
  case VolumeClass.apfsLocal.rawValue:
    rejectArguments(options, for: .configure)
    let root = ProbePaths.dataDirectory.appending(
      path: "local/\(VolumeClass.apfsLocal.rootName)", directoryHint: .isDirectory)
    let config = ClassConfig(volumeClass: .apfsLocal, root: root.fileSystemPath)
    candidates.append((config, nearestExistingAncestor(root)))

  case "external":
    let values = parseOptions(options, allowed: ["--apfs", "--exfat"], for: .configure)
    guard !values.isEmpty else {
      fail("configure external: serve --apfs <punto> e/o --exfat <punto>\n\n\(usage)", status: 2)
    }
    for (option, volumeClass) in [
      ("--apfs", VolumeClass.externalAPFS), ("--exfat", VolumeClass.externalExFAT),
    ] {
      guard let point = values[option] else { continue }
      let mountURL = URL(filePath: point, directoryHint: .isDirectory)
      var info = statfs()
      let canonical = VolumeGuard.canonicalPath(mountURL.fileSystemPath)
      guard statfs(canonical, &info) == 0,
        withUnsafeBytes(
          of: info.f_mntonname,
          { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }) == canonical
      else {
        fail(
          "fsbench configure \(volumeClass.rawValue): \(point) non è un punto di montaggio",
          status: 1)
      }
      let base = URL(filePath: canonical, directoryHint: .isDirectory)
      let root = base.appending(path: volumeClass.rootName, directoryHint: .isDirectory)
      candidates.append(
        (ClassConfig(volumeClass: volumeClass, root: root.fileSystemPath), base))
    }

  case VolumeClass.syncGDrive.rawValue:
    let values = parseOptions(options, allowed: ["--my-drive"], for: .configure)
    guard let myDrive = values["--my-drive"] else {
      fail("configure sync-gdrive: serve --my-drive <percorso di My Drive>\n\n\(usage)", status: 2)
    }
    let base = URL(filePath: myDrive, directoryHint: .isDirectory).standardizedFileURL
    guard VolumeInspector.isReadableDirectory(base.fileSystemPath) else {
      fail("fsbench configure sync-gdrive: \(myDrive) non è una cartella leggibile", status: 1)
    }
    let root = base.appending(path: VolumeClass.syncGDrive.rootName, directoryHint: .isDirectory)
    candidates.append((ClassConfig(volumeClass: .syncGDrive, root: root.fileSystemPath), base))

  case VolumeClass.networkSMB.rawValue:
    configureSMB(options)
    return

  default:
    fail("configure: classe sconosciuta \(target)\n\n\(usage)", status: 2)
  }

  var refusals: [String] = []
  var accepted: [(ClassConfig, VolumeInspection, GuardOutcome)] = []
  for (config, probe) in candidates {
    let inspection = VolumeInspector.inspect(config, probing: probe)
    let outcome = VolumeGuard.check(config.volumeClass, config: config, facts: inspection)
    switch outcome {
    case .refused(let reason):
      refusals.append("fsbench configure \(config.volumeClass.rawValue): guardia: \(reason)")
    case .ok:
      accepted.append((config, inspection, outcome))
    }
  }
  guard refusals.isEmpty else { fail(refusals.joined(separator: "\n"), status: 1) }

  var volumeConfig = loadVolumeConfig(for: .configure)
  for (config, inspection, outcome) in accepted {
    var config = config
    if config.volumeClass.isExternal { config.deviceIdentifier = inspection.deviceIdentifier }
    do {
      try FileManager.default.createDirectory(at: config.rootURL, withIntermediateDirectories: true)
    } catch {
      fail(
        "fsbench configure: radice \(config.root) non creata: \(error.localizedDescription)",
        status: 1)
    }
    if outcome.testOnly {
      FileHandle.standardError.write(
        Data(
          ("nota: \(config.volumeClass.rawValue) accettata solo per "
            + "\(VolumeGuard.allowVirtualVariable)=1: le misure saranno testOnly\n").utf8))
    }
    volumeConfig.set(config)
  }
  do {
    try volumeConfig.save()
  } catch {
    fail("fsbench configure: configurazione non salvata: \(error.localizedDescription)", status: 1)
  }
  for (config, _, _) in accepted {
    print("CONFIGURATO \(config.volumeClass.rawValue) \(config.root)")
  }
}

/// `configure network-smb --share-dir <dir> --url smb://<utente>@127.0.0.1/<condivisione>`.
///
/// Il montaggio non esiste ancora (lo fa `mount-smb`, che legge l'URL da qui): si controllano la
/// forma dell'URL, senza password, e la cartella condivisa, in cui si crea `spike02`.
func configureSMB(_ options: ArraySlice<String>) {
  let values = parseOptions(options, allowed: ["--share-dir", "--url"], for: .configure)
  guard let shareDir = values["--share-dir"], let urlString = values["--url"] else {
    fail(
      "configure network-smb: servono --share-dir <dir> e --url smb://<utente>@127.0.0.1/<c>\n\n"
        + usage, status: 2)
  }
  let url: URL
  do {
    url = try SMBMount.parse(urlString).url
  } catch {
    fail("fsbench configure network-smb: \(error.localizedDescription)", status: 1)
  }
  guard url.host() == "127.0.0.1" else {
    fail("fsbench configure network-smb: l'host deve essere 127.0.0.1 (loopback)", status: 1)
  }
  let backing = URL(
    filePath: VolumeGuard.canonicalPath(shareDir), directoryHint: .isDirectory)
  guard VolumeInspector.isReadableDirectory(backing.fileSystemPath) else {
    fail("fsbench configure network-smb: \(shareDir) non è una cartella leggibile", status: 1)
  }
  let mountPoint = ProbePaths.dataDirectory.appending(path: "mnt-smb", directoryHint: .isDirectory)
  let root = mountPoint.appending(
    path: VolumeClass.networkSMB.rootName, directoryHint: .isDirectory)
  let config = ClassConfig(
    volumeClass: .networkSMB, root: root.fileSystemPath, mountPoint: mountPoint.fileSystemPath,
    backingDir: backing.fileSystemPath, smbURL: url.absoluteString)
  var volumeConfig = loadVolumeConfig(for: .configure)
  do {
    try FileManager.default.createDirectory(
      at: backing.appending(path: VolumeClass.networkSMB.rootName, directoryHint: .isDirectory),
      withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
    volumeConfig.set(config)
    try volumeConfig.save()
  } catch {
    fail("fsbench configure network-smb: \(error.localizedDescription)", status: 1)
  }
  print("CONFIGURATO network-smb \(config.root)")
}

/// `check-volumes`: una riga `VOLUME` per classe configurata.
func checkVolumes() -> Int32 {
  let volumeConfig = loadVolumeConfig(for: .checkVolumes)
  guard !volumeConfig.classes.isEmpty else {
    fail("fsbench check-volumes: nessuna classe configurata, esegui fsbench configure", status: 1)
  }
  var allOK = true
  for config in volumeConfig.classes {
    let (inspection, outcome) = VolumeGuard.verify(config)
    print(
      TerminalLine.volume(
        inspection.facts, guard: outcome.terminalValue, present: inspection.rootPresent))
    allOK = allOK && inspection.rootPresent && outcome.isOK
  }
  return allOK ? 0 : 1
}

/// La configurazione di `network-smb` con punto di montaggio e URL, oppure l'uscita con 1.
func smbConfig(for subcommand: Subcommand) -> (ClassConfig, URL) {
  guard let config = loadVolumeConfig(for: subcommand)[.networkSMB],
    let mountPoint = config.mountPoint
  else {
    fail("fsbench \(subcommand.rawValue): network-smb non configurata", status: 1)
  }
  return (config, URL(filePath: mountPoint, directoryHint: .isDirectory))
}

/// `mount-smb`: monta la condivisione e verifica la guardia.
func mountSMB() -> Int32 {
  let (config, mountPoint) = smbConfig(for: .mountSMB)
  if !SMBMount.isMounted(at: mountPoint) {
    do {
      guard let smbURL = config.smbURL else { throw SMBMountError.invalidURL("URL assente") }
      let url = try SMBMount.parse(smbURL).url
      try SMBMount.mount(url: url, at: mountPoint, password: try SMBMount.password())
    } catch {
      fail("fsbench mount-smb: \(error.localizedDescription)", status: 1)
    }
  }
  print("MONTATO network-smb \(mountPoint.fileSystemPath)")
  let (_, outcome) = VolumeGuard.verify(config)
  guard outcome.isOK else {
    FileHandle.standardError.write(
      Data("fsbench mount-smb: guardia: \(outcome.terminalValue)\n".utf8))
    return 1
  }
  return 0
}

/// `unmount-smb`: smonta la condivisione, se è montata.
func unmountSMB() -> Int32 {
  let (_, mountPoint) = smbConfig(for: .unmountSMB)
  guard SMBMount.isMounted(at: mountPoint) else {
    print("NON-MONTATO network-smb \(mountPoint.fileSystemPath)")
    return 0
  }
  do {
    try SMBMount.unmount(at: mountPoint)
  } catch {
    fail("fsbench unmount-smb: \(error.localizedDescription)", status: 1)
  }
  print("SMONTATO network-smb \(mountPoint.fileSystemPath)")
  return 0
}

/// `teardown [--class <c>|--all]`: rimuove le sole radici di prova, dopo la guardia, e smonta SMB.
/// Non cancella mai partizioni né volumi.
func teardown(_ arguments: ArraySlice<String>) -> Int32 {
  let volumeConfig = loadVolumeConfig(for: .teardown)
  var selected = volumeConfig.classes
  switch Array(arguments) {
  case [], ["--all"]:
    break
  case let list where list.count == 2 && list[0] == "--class":
    guard let volumeClass = VolumeClass(rawValue: list[1]) else {
      fail("teardown: classe sconosciuta \(list[1])\n\n\(usage)", status: 2)
    }
    guard let config = volumeConfig[volumeClass] else {
      fail("fsbench teardown: \(volumeClass.rawValue) non configurata", status: 1)
    }
    selected = [config]
  default:
    fail("teardown: argomenti non validi\n\n\(usage)", status: 2)
  }

  var failed = false
  for config in selected {
    let name = config.volumeClass.rawValue
    let (inspection, outcome) = VolumeGuard.verify(config)
    if inspection.rootPresent {
      if case .refused(let reason) = outcome {
        FileHandle.standardError.write(Data("fsbench teardown \(name): guardia: \(reason)\n".utf8))
        failed = true
        continue
      }
      do {
        if config.volumeClass == .syncGDrive {
          try FileManager.default.trashItem(at: config.rootURL, resultingItemURL: nil)
        } else {
          try FileManager.default.removeItem(at: config.rootURL)
        }
      } catch {
        FileHandle.standardError.write(
          Data("fsbench teardown \(name): \(error.localizedDescription)\n".utf8))
        failed = true
        continue
      }
      print("RIMOSSO \(name) \(config.root)")
    }
    if config.volumeClass == .networkSMB, let mountPoint = config.mountPoint {
      let mountURL = URL(filePath: mountPoint, directoryHint: .isDirectory)
      if SMBMount.isMounted(at: mountURL) {
        do {
          try SMBMount.unmount(at: mountURL)
          print("SMONTATO network-smb \(mountPoint)")
        } catch {
          FileHandle.standardError.write(
            Data("fsbench teardown network-smb: \(error.localizedDescription)\n".utf8))
          failed = true
        }
      }
    }
  }
  return failed ? 1 : 0
}

/// Le opzioni `--class <c> [--repetitions N]` di `identity`, `matrix`, `events` e delle prove
/// manuali; `erase-history` ammette solo `--class`.
func parseTrialOptions(
  _ arguments: ArraySlice<String>, for subcommand: Subcommand, defaultRepetitions: Int = 5
) -> (VolumeClass, Int) {
  let allowed: Set<String> =
    subcommand == .eraseHistory ? ["--class"] : ["--class", "--repetitions"]
  let values = parseOptions(arguments, allowed: allowed, for: subcommand)
  guard let name = values["--class"] else {
    fail("\(subcommand.rawValue): serve --class <classe>\n\n\(usage)", status: 2)
  }
  guard let volumeClass = VolumeClass(rawValue: name) else {
    fail("\(subcommand.rawValue): classe sconosciuta \(name)\n\n\(usage)", status: 2)
  }
  var repetitions = defaultRepetitions
  if let raw = values["--repetitions"] {
    guard let value = Int(raw), value >= 1 else {
      fail("\(subcommand.rawValue): --repetitions vuole un intero ≥ 1\n\n\(usage)", status: 2)
    }
    repetitions = value
  }
  return (volumeClass, repetitions)
}

/// `identity`, `matrix` ed `events`: guardia della classe, prove, `PartialRun` con i `VolumeFacts`
/// della classe (e, per `identity` e `matrix`, della destinazione) e la riga
/// `MISURA-PARZIALE <percorso>`. Un rifiuto della guardia o un errore delle prove esce con 1.
func runTrials(_ subcommand: Subcommand, _ arguments: ArraySlice<String>) {
  let (volumeClass, repetitions) = parseTrialOptions(arguments, for: subcommand)
  let volumeConfig = loadVolumeConfig(for: subcommand)
  let name = "fsbench \(subcommand.rawValue) \(volumeClass.rawValue)"
  guard let classConfig = volumeConfig[volumeClass] else {
    fail("\(name): classe non configurata, esegui fsbench configure", status: 1)
  }
  let (inspection, outcome) = VolumeGuard.verify(classConfig)
  if case .refused(let reason) = outcome { fail("\(name): guardia: \(reason)", status: 1) }
  let target: CrossVolumeTarget =
    subcommand == .events
    ? .unavailable("non usata dagli eventi")
    : CrossVolumeTarget.resolve(for: volumeClass, config: volumeConfig)
  let startedAt = MeasurementWriter.timestamp(Date())

  var partial: PartialRun
  do {
    partial = PartialRun(
      kind: subcommand.rawValue, volumeClass: volumeClass.rawValue, startedAt: startedAt,
      host: HostFingerprint.current(), fixturesDigest: try Fixtures.manifestDigest(),
      testOnly: outcome.testOnly || target.testOnly,
      volumes: [inspection.facts] + (target.facts.map { [$0] } ?? []))
    let emit: (String) -> Void = { print($0) }
    switch subcommand {
    case .identity:
      partial.identity = try IdentityTrials.run(
        volumeClass: volumeClass, config: volumeConfig, repetitions: repetitions, print: emit)
    case .events:
      partial.events = try EventTrials.run(
        volumeClass: volumeClass, config: volumeConfig, repetitions: repetitions, print: emit)
    default:
      partial.matrix = try MatrixTrials.run(
        volumeClass: volumeClass, config: volumeConfig, repetitions: repetitions, print: emit)
    }
    let written = try MeasurementWriter.writePartial(partial)
    print("MISURA-PARZIALE \(written.fileSystemPath)")
  } catch {
    fail("\(name): \(error.localizedDescription)", status: 1)
  }
}

/// Le prove manuali `remote-change`, `unplug-cycle` ed `erase-history`: un `PartialRun` di tipo
/// `manual-<sottocomando>`, così che le prove manuali della stessa classe non si sovrappongano.
///
/// `erase-history` senza `--consenti-cancellazione` esce con 2 **prima** di leggere la
/// configurazione o toccare un volume. Una classe non ammessa dal sottocomando esce con 2.
func runManual(_ subcommand: Subcommand, _ arguments: ArraySlice<String>) {
  var options = arguments
  var allowErase = false
  if subcommand == .eraseHistory {
    allowErase = options.contains(ManualTrials.eraseOption)
    options = ArraySlice(options.filter { $0 != ManualTrials.eraseOption })
  }
  let (volumeClass, repetitions) = parseTrialOptions(
    options, for: subcommand, defaultRepetitions: 3)
  let allowedClasses: [VolumeClass] =
    subcommand == .remoteChange ? [.syncGDrive] : [.externalAPFS, .externalExFAT]
  guard allowedClasses.contains(volumeClass) else {
    fail(
      "\(subcommand.rawValue): classe \(volumeClass.rawValue) non ammessa, attese: "
        + allowedClasses.map(\.rawValue).joined(separator: ", ") + "\n\n\(usage)", status: 2)
  }
  guard subcommand != .eraseHistory || allowErase else {
    fail(
      "erase-history: la prova cancella la partizione di \(volumeClass.rawValue); "
        + "serve \(ManualTrials.eraseOption). Nessuna azione eseguita.", status: 2)
  }

  let volumeConfig = loadVolumeConfig(for: subcommand)
  let name = "fsbench \(subcommand.rawValue) \(volumeClass.rawValue)"
  guard let classConfig = volumeConfig[volumeClass] else {
    fail("\(name): classe non configurata, esegui fsbench configure", status: 1)
  }
  let (inspection, outcome) = VolumeGuard.verify(classConfig)
  if case .refused(let reason) = outcome { fail("\(name): guardia: \(reason)", status: 1) }
  let startedAt = MeasurementWriter.timestamp(Date())
  do {
    var partial = PartialRun(
      kind: "manual-\(subcommand.rawValue)", volumeClass: volumeClass.rawValue,
      startedAt: startedAt, host: HostFingerprint.current(),
      fixturesDigest: try Fixtures.manifestDigest(), testOnly: outcome.testOnly,
      volumes: [inspection.facts])
    let emit: (String) -> Void = { print($0) }
    switch subcommand {
    case .remoteChange:
      partial.events = [
        try ManualTrials.remoteChange(
          config: volumeConfig, repetitions: repetitions, waitForEnter: { _ = readLine() },
          print: emit)
      ]
    case .unplugCycle:
      let result = try ManualTrials.unplugCycle(
        volumeClass: volumeClass, config: volumeConfig, repetitions: repetitions, print: emit)
      partial.events = [result.events]
      partial.identity = result.identity
    default:
      partial.events = [
        try ManualTrials.eraseHistory(
          volumeClass: volumeClass, config: volumeConfig, allowErase: allowErase, print: emit)
      ]
    }
    let written = try MeasurementWriter.writePartial(partial)
    print("MISURA-PARZIALE \(written.fileSystemPath)")
  } catch {
    fail("\(name): \(error.localizedDescription)", status: 1)
  }
}

/// `dataless prepare|run --class <c>`: solo `sync-gdrive` e `network-smb`; una classe diversa
/// esce con 2. `run` scrive un `PartialRun` di tipo `dataless`; `prepare` salva lo stato in
/// `<dati>/dataless-<classe>.json`. Una preparazione mancante o un errore esce con 1.
func runDataless(_ arguments: ArraySlice<String>) {
  guard let action = arguments.first, action == "prepare" || action == "run" else {
    fail("dataless: serve prepare o run\n\n\(usage)", status: 2)
  }
  let values = parseOptions(arguments.dropFirst(), allowed: ["--class"], for: .dataless)
  guard let className = values["--class"], let volumeClass = VolumeClass(rawValue: className)
  else {
    fail("dataless \(action): serve --class sync-gdrive|network-smb\n\n\(usage)", status: 2)
  }
  guard volumeClass == .syncGDrive || volumeClass == .networkSMB else {
    fail(
      "dataless \(action): classe \(className) non ammessa, attese: sync-gdrive, network-smb\n\n"
        + usage, status: 2)
  }
  let volumeConfig = loadVolumeConfig(for: .dataless)
  do {
    try RunAll.perform(
      action == "prepare" ? .datalessPrepare : .dataless, volumeClass: volumeClass,
      config: volumeConfig, repetitions: 1, print: { print($0) })
  } catch {
    fail("fsbench dataless \(action) \(className): \(error.localizedDescription)", status: 1)
  }
}

/// `enumeration --class <c> [--repetitions N]`: un `PartialRun` di tipo `enumeration`.
func runEnumeration(_ arguments: ArraySlice<String>) {
  let (volumeClass, repetitions) = parseTrialOptions(arguments, for: .enumeration)
  let volumeConfig = loadVolumeConfig(for: .enumeration)
  do {
    try RunAll.perform(
      .enumeration, volumeClass: volumeClass, config: volumeConfig, repetitions: repetitions,
      print: { print($0) })
  } catch {
    fail("fsbench enumeration \(volumeClass.rawValue): \(error.localizedDescription)", status: 1)
  }
}

/// `combine <file>… [--out <percorso>]`: scrive la misura e stampa `MISURA <percorso>`, poi una
/// riga `MECCANISMO` per classe e la combinazione adottata. Con `invalid` non vuoto stampa anche
/// `MISURA NON VALIDA` e un `MOTIVO <motivo>` per voce, ed esce con 1.
func combine(_ arguments: ArraySlice<String>) -> Int32 {
  var files: [URL] = []
  var output: URL?
  var remaining = arguments
  while let argument = remaining.first {
    if argument == "--out" {
      guard let path = remaining.dropFirst().first else {
        fail("combine: --out vuole un percorso\n\n\(usage)", status: 2)
      }
      output = URL(filePath: path, directoryHint: .notDirectory)
      remaining = remaining.dropFirst(2)
    } else if argument.hasPrefix("--") {
      fail("combine: opzione sconosciuta \(argument)\n\n\(usage)", status: 2)
    } else {
      files.append(URL(filePath: argument, directoryHint: .notDirectory))
      remaining = remaining.dropFirst()
    }
  }
  guard !files.isEmpty else { fail("combine: serve almeno un parziale\n\n\(usage)", status: 2) }
  do {
    let measurement = try Combine.merge(files: files)
    let destination =
      output
      ?? ProbePaths.runs.appending(
        path: "\(measurement.measurementId).json", directoryHint: .notDirectory)
    try FileManager.default.createDirectory(
      at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Combine.redactingAccounts(MeasurementWriter.jsonData(measurement))
      .write(to: destination, options: .atomic)
    print("MISURA \(destination.fileSystemPath)")
    print("COMBINAZIONE " + measurement.adoptedCombination.joined(separator: ","))
    for mechanism in measurement.mechanisms {
      print(
        "MECCANISMO \(mechanism.volumeClass) \(mechanism.mechanism) "
          + "limitato=\(TerminalLine.yesNo(mechanism.limited))"
          + mechanism.reasons.map { " ragione=\($0.replacingOccurrences(of: " ", with: "_"))" }
          .joined())
    }
    if measurement.testOnly {
      FileHandle.standardError.write(Data("nota: misura testOnly, non versionabile\n".utf8))
    }
    guard measurement.invalid.isEmpty else {
      print("MISURA NON VALIDA")
      for reason in measurement.invalid { print("MOTIVO \(reason)") }
      return 1
    }
    return 0
  } catch {
    fail("fsbench combine: \(error.localizedDescription)", status: 1)
  }
}

/// `run-all [--repetitions N]`.
func runAll(_ arguments: ArraySlice<String>) -> Int32 {
  let values = parseOptions(arguments, allowed: ["--repetitions"], for: .runAll)
  var repetitions = 5
  if let raw = values["--repetitions"] {
    guard let value = Int(raw), value >= 1 else {
      fail("run-all: --repetitions vuole un intero ≥ 1\n\n\(usage)", status: 2)
    }
    repetitions = value
  }
  let volumeConfig = loadVolumeConfig(for: .runAll)
  return RunAll.run(config: volumeConfig, repetitions: repetitions, print: { print($0) }) ? 0 : 1
}

/// `external-op <op> <percorsi>`: il corpo del processo figlio che fa le veci di un'altra
/// applicazione. Esce con 0, con 1 e il motivo se l'operazione fallisce, con 2 per un uso errato.
func externalOp(_ arguments: ArraySlice<String>) -> Int32 {
  guard let name = arguments.first, let op = ExternalOp(rawValue: name) else {
    fail(
      "external-op: operazione sconosciuta \(arguments.first ?? "")\n\n\(usage)", status: 2)
  }
  do {
    try op.perform(Array(arguments.dropFirst()))
  } catch ExternalOpError.usage(let message) {
    fail("\(message)\n\n\(usage)", status: 2)
  } catch {
    fail("fsbench external-op \(name): \(error.localizedDescription)", status: 1)
  }
  return 0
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
    let manifest = try makeFixtures(into: ProbePaths.fixtures, force: force)
    for entry in manifest.files {
      print("FIXTURE \(entry.path) sha256=\(entry.sha256) size=\(entry.size)")
    }
  } catch {
    fail("fsbench make-fixtures: \(error.localizedDescription)", status: 1)
  }

case .verifyFixtures:
  rejectArguments(rest, for: subcommand)
  do {
    let manifest = try verifyFixtures(at: ProbePaths.fixtures)
    print("FIXTURE ok file=\(manifest.files.count)")
  } catch {
    fail("fsbench verify-fixtures: \(error.localizedDescription)", status: 1)
  }

case .configure:
  configure(rest)

case .checkVolumes:
  rejectArguments(rest, for: subcommand)
  exit(checkVolumes())

case .mountSMB:
  rejectArguments(rest, for: subcommand)
  exit(mountSMB())

case .unmountSMB:
  rejectArguments(rest, for: subcommand)
  exit(unmountSMB())

case .teardown:
  exit(teardown(rest))

case .identity, .matrix, .events:
  runTrials(subcommand, rest)

case .remoteChange, .unplugCycle, .eraseHistory:
  runManual(subcommand, rest)

case .externalOp:
  exit(externalOp(rest))

case .dataless:
  runDataless(rest)

case .enumeration:
  runEnumeration(rest)

case .combine:
  exit(combine(rest))

case .runAll:
  exit(runAll(rest))
}
