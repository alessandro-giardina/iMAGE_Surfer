import Darwin
import Foundation

/// Le prove automatiche sugli eventi (AC-3, AC-4), nell'ordine di esecuzione.
public enum EventTrialKind: String, Sendable, Equatable, CaseIterable {
  /// Creazione, rinomina, modifica ed eliminazione eseguite dal banco.
  case localWrite = "E01-local-write"
  /// Le stesse operazioni eseguite da `fsbench external-op`.
  case otherProcess = "E02-other-process"
  /// Le stesse operazioni eseguite da un altro client: su SMB, nella cartella condivisa.
  case otherClient = "E03-other-client"
  /// Flag a smontaggio e rimontaggio sui due flussi, e sopravvivenza del flusso aperto.
  case unmountRemount = "E04-unmount-remount"
  /// Riproduzione da un id salvato, dopo un ciclo di smontaggio per esterni e SMB.
  case persistedId = "E05-persisted-id"
  /// Cronologia non disponibile: scrive `E06-H1` e, su SMB, `E06-H3`. `E06-H2` è manuale.
  case historyUnavailable = "E06-history-unavailable"
  /// Rinomina ed eliminazione di un file con `UF_TRACKED`.
  case trackedRename = "E07-tracked-rename"
}

/// Le prove sugli eventi su una classe, con un `EventRecorder` sulla radice di prova.
///
/// Un evento corrisponde a un'operazione se il suo percorso, standardizzato e con i link risolti,
/// è quello del bersaglio, o quello vecchio per una rinomina, e se è arrivato dopo l'ultimo evento
/// già visto prima dell'operazione. La latenza è `(uptimeNs dell'evento − uptimeNs di fine
/// operazione) / 1e6`; un evento arrivato prima della fine osservata dell'operazione (per esempio
/// mentre il processo figlio di E02 esce) vale 0. Una scadenza è `consegnato=no`, non un errore.
public enum EventTrials {
  /// L'identificativo della provocazione H1: riproduzione da `sinceWhen = 1`.
  public static let historyH1 = "E06-H1"
  /// L'identificativo della provocazione H2: cancellazione della partizione (manuale).
  public static let historyH2 = "E06-H2"
  /// L'identificativo della provocazione H3: archivio FSEvents assente su SMB.
  public static let historyH3 = "E06-H3"
  /// Il motivo di non applicabilità di E03 su APFS ed esterni.
  public static let singleMacReason = "un solo Mac: nessun altro client"
  /// Ripetizioni massime di E06.
  public static let historyRepetitions = 3
  /// Modifiche fatte fra il salvataggio dell'id e la riproduzione di E05.
  public static let persistedChanges = 3
  /// Pausa di E05 fra le modifiche e la riproduzione, a flusso chiuso: modella l'app chiusa mentre
  /// il volume cambia. `fseventsd` scrive gli eventi nella cronologia con circa un secondo di
  /// ritardo, e una riproduzione immediata li consegna **dopo** `HistoryDone`, come eventi dal vivo
  /// (sonda del 2026-11-29 su `apfs-local`: 0 su 3 prima di `HistoryDone` senza pausa, 3 su 3 con
  /// 2 s, 10 s e 35 s).
  public static let persistedSettle: TimeInterval = 5
  /// Dopo `HistoryDone`, l'attesa delle modifiche arrivate in ritardo, registrate in `note` come
  /// `dopoHistoryDone`: non contano in `replayed`.
  public static let lateWindow: TimeInterval = 1
  /// Attesa di un evento, 30 s per `sync-gdrive`.
  public static let eventTimeout: TimeInterval = 10
  public static let driveEventTimeout: TimeInterval = 30
  /// Attesa di `HistoryDone` in una riproduzione.
  public static let historyTimeout: TimeInterval = 30
  /// Osservazione dei flag dopo lo smontaggio e dopo il rimontaggio di E04.
  public static let observationWindow: TimeInterval = 10

  /// L'attesa di un evento sulla classe.
  public static func eventTimeout(for volumeClass: VolumeClass) -> TimeInterval {
    volumeClass == .syncGDrive ? driveEventTimeout : eventTimeout
  }

  /// Esegue le prove sulla classe, `repetitions` volte ciascuna (E06 al più 3), e stampa una riga
  /// `PROVA <classe> <prova> #<n> consegnato=… latenzaMs=… flag=<a|b|…> …` per ripetizione.
  ///
  /// I file si creano in `events/` sotto la radice di prova (per E03 su SMB, nella cartella
  /// condivisa) e si rimuovono alla fine di ogni ripetizione, sotto le sole radici di prova.
  ///
  /// - Parameters:
  ///   - kinds: un sottoinsieme delle prove, per i test.
  ///   - executable: il binario `fsbench` eseguito come processo figlio in E02.
  ///   - observationWindow: l'osservazione dei flag di E04 dopo lo smontaggio e dopo il
  ///     rimontaggio; i test la accorciano.
  /// - Throws: `TrialError` se la classe non è configurata o la guardia rifiuta; l'errore di un
  ///   passo del banco (scrittura, processo figlio, ciclo di `MountControl` non riuscito).
  public static func run(
    volumeClass: VolumeClass, config: VolumeConfig, repetitions: Int,
    kinds: [EventTrialKind] = EventTrialKind.allCases,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment,
    executable: String = ExternalOp.currentExecutable,
    observationWindow: TimeInterval = observationWindow,
    print: (String) -> Void
  ) throws -> [EventTrial] {
    let classConfig = try TrialSupport.verifiedConfig(
      volumeClass, config: config, allowVirtual: allowVirtual)
    let bench = EventBench(
      volumeClass: volumeClass, config: config, classConfig: classConfig,
      allowVirtual: allowVirtual, executable: executable, observationWindow: observationWindow)
    let count = max(repetitions, 1)
    var trials: [EventTrial] = []
    for kind in kinds {
      switch kind {
      case .localWrite, .otherProcess:
        trials.append(
          try bench.operationsTrial(
            kind, actor: kind == .localWrite ? .bench : .child, count, print))
      case .otherClient:
        switch volumeClass {
        case .networkSMB:
          trials.append(try bench.operationsTrial(kind, actor: .shareDirectory, count, print))
        case .syncGDrive:
          continue  // manuale: `fsbench remote-change`
        case .apfsLocal, .externalAPFS, .externalExFAT:
          trials.append(bench.notApplicable(kind.rawValue, reason: singleMacReason, print))
        }
      case .unmountRemount:
        trials.append(try bench.unmountRemountTrial(count, print))
      case .persistedId:
        trials.append(try bench.persistedIdTrial(count, print))
      case .historyUnavailable:
        trials += try bench.historyTrials(min(count, historyRepetitions), print)
      case .trackedRename:
        trials.append(try bench.trackedTrial(count, print))
      }
    }
    return trials
  }

  // MARK: - Supporto condiviso con le prove manuali

  /// L'istante corrente su `CLOCK_UPTIME_RAW`, in nanosecondi.
  static func uptimeNs() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

  /// Il registratore avviato su `paths`, dopo una breve pausa perché il flusso sia attivo.
  static func startedRecorder(
    _ paths: [String], sinceWhen: UInt64 = EventRecorder.sinceNow
  ) throws -> EventRecorder {
    let recorder = EventRecorder(paths: paths, sinceWhen: sinceWhen)
    try recorder.start()
    Thread.sleep(forTimeInterval: 0.1)
    return recorder
  }

  /// L'id più alto fra gli eventi già ricevuti, 0 se nessuno.
  static func highestEventId(_ recorder: EventRecorder) -> UInt64 {
    recorder.events().map(\.eventId).max() ?? 0
  }

  /// Gli eventi ricevuti fino a `HistoryDone` compreso, attendendolo al più `timeout` secondi, e
  /// se è arrivato.
  static func replayUntilHistoryDone(
    _ recorder: EventRecorder, timeout: TimeInterval
  ) -> (events: [RecordedEvent], historyDone: Bool) {
    let done = recorder.waitFor(timeout: timeout) { $0.isHistoryDone }
    let events = recorder.events()
    guard let done, let index = events.firstIndex(of: done) else { return (events, false) }
    return (Array(events[...index]), true)
  }

  /// I flag di `events`, uniti per nome, senza gli eventi sui marcatori della guardia
  /// (`RecordedEvent.isGuardMarker`): su `network-smb` `MountControl.cycle` riesegue la guardia
  /// prima dello smontaggio e dopo il rimontaggio, e il suo marcatore nella radice non è misura.
  static func flags(of events: [RecordedEvent]) -> [String] {
    EventFlags.union(events.filter { !$0.isGuardMarker }.map(\.flagNames))
  }

  /// Le corrispondenze per percorso: il percorso dell'evento, così com'è o con i link risolti, è
  /// uno dei bersagli risolti.
  struct PathMatcher {
    let targets: Set<String>
    let names: Set<String>

    init(_ urls: [URL]) {
      targets = Set(urls.map { VolumeGuard.canonicalPath($0.fileSystemPath) })
      names = Set(urls.map(\.lastPathComponent))
    }

    func matches(_ event: RecordedEvent) -> Bool {
      if targets.contains(event.path) { return true }
      guard names.contains((event.path as NSString).lastPathComponent) else { return false }
      return targets.contains(VolumeGuard.canonicalPath(event.path))
    }
  }

  /// L'esito di un'operazione osservata.
  struct OperationOutcome {
    var name: String
    var delivered: Bool
    var latencyMs: Double?
    var flags: [String]
  }

  /// Esegue `body` e attende sul registratore un evento sui `targets`, al più `timeout` secondi.
  static func observe(
    _ name: String, recorder: EventRecorder, targets: [URL], timeout: TimeInterval,
    _ body: () throws -> Void
  ) throws -> OperationOutcome {
    recorder.flush()
    let baseline = highestEventId(recorder)
    let matcher = PathMatcher(targets)
    let matching: (RecordedEvent) -> Bool = { $0.eventId > baseline && matcher.matches($0) }
    try body()
    let end = uptimeNs()
    guard let first = recorder.waitFor(timeout: timeout, where: matching) else {
      return OperationOutcome(name: name, delivered: false, latencyMs: nil, flags: [])
    }
    recorder.flush()
    let latency = first.uptimeNs > end ? Double(first.uptimeNs - end) / 1e6 : 0
    return OperationOutcome(
      name: name, delivered: true, latencyMs: latency,
      flags: flags(of: recorder.events().filter(matching)))
  }

  /// La ripetizione che riassume le operazioni: consegnata se tutte lo sono, con la latenza
  /// peggiore fra le consegnate, i flag uniti e l'esito di ciascuna in `note`.
  static func summarize(_ outcomes: [OperationOutcome], rep: Int, note extra: String? = nil)
    -> EventRep
  {
    let latencies = outcomes.compactMap(\.latencyMs)
    let detail = outcomes.map { outcome in
      "\(outcome.name)=" + (outcome.latencyMs.map { "sì/\(format($0))ms" } ?? "no")
    }
    return EventRep(
      rep: rep, delivered: outcomes.allSatisfy(\.delivered), latencyMs: latencies.max(),
      flags: EventFlags.union(outcomes.map(\.flags)),
      note: ([extra].compactMap { $0 } + detail).joined(separator: " "))
  }

  /// I campi della riga `PROVA` di una ripetizione con operazioni.
  static func operationFields(_ rep: EventRep, _ outcomes: [OperationOutcome]) -> [(
    String, String
  )] {
    [
      ("consegnato", TerminalLine.yesNo(rep.delivered)),
      ("latenzaMs", rep.latencyMs.map(format) ?? TerminalLine.missing),
      ("flag", EventFlags.terminalValue(rep.flags)),
    ] + outcomes.map { ($0.name, TerminalLine.yesNo($0.delivered)) }
  }

  /// Un numero con una cifra decimale.
  static func format(_ value: Double) -> String { String(format: "%.1f", value) }
}

/// Lo stato di una esecuzione delle prove sugli eventi su una classe.
struct EventBench {
  /// Chi esegue le operazioni di E01–E03.
  enum Actor {
    /// Il processo del banco.
    case bench
    /// Il processo figlio `fsbench external-op`.
    case child
    /// Il banco, direttamente nella cartella condivisa di SMB: per il client è un altro client.
    case shareDirectory
  }

  let volumeClass: VolumeClass
  let config: VolumeConfig
  let classConfig: ClassConfig
  let allowVirtual: Bool
  let executable: String
  let observationWindow: TimeInterval

  var root: URL { classConfig.rootURL }
  var directory: URL { root.appending(path: "events", directoryHint: .isDirectory) }
  var timeout: TimeInterval { EventTrials.eventTimeout(for: volumeClass) }

  /// La radice di prova nella cartella condivisa di SMB, `<backingDir>/spike02`.
  var shareRoot: URL? {
    classConfig.backingDir.map {
      URL(filePath: $0, directoryHint: .isDirectory).appending(
        path: VolumeClass.networkSMB.rootName, directoryHint: .isDirectory)
    }
  }

  /// Le radici sotto cui il banco può rimuovere file.
  var roots: [URL] { [root] + (shareRoot.map { [$0] } ?? []) }

  func line(_ trial: String, _ rep: Int, _ fields: [(String, String)]) -> String {
    TerminalLine.prova(volumeClass: volumeClass.rawValue, trial: trial, rep: rep, fields: fields)
  }

  func notApplicable(_ trialId: String, reason: String, _ print: (String) -> Void) -> EventTrial {
    print(line(trialId, 1, [("esito", Outcome.nonApplicabile.rawValue), ("motivo", reason)]))
    return EventTrial(
      volumeClass: volumeClass.rawValue, trialId: trialId, manual: false,
      notApplicableReason: reason, reps: [])
  }

  func file(_ name: String) -> URL {
    directory.appending(path: name, directoryHint: .notDirectory)
  }

  func prepareDirectory() throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  // MARK: - E01, E02, E03

  /// Creazione, rinomina, modifica ed eliminazione di `events/<id>-<n>.jpg`, eseguite da `actor`.
  func operationsTrial(
    _ kind: EventTrialKind, actor: Actor, _ count: Int, _ print: (String) -> Void
  ) throws -> EventTrial {
    try prepareDirectory()
    var actingDirectory = directory
    if actor == .shareDirectory {
      guard let shareRoot else {
        throw TrialError.guardRefused(volumeClass, "cartella condivisa non configurata")
      }
      actingDirectory = shareRoot.appending(path: "events", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(
        at: actingDirectory, withIntermediateDirectories: true)
    }
    let recorder = try EventTrials.startedRecorder([root.fileSystemPath])
    defer { recorder.stop() }

    var reps: [EventRep] = []
    for rep in 1...count {
      let prefix = String(kind.rawValue.prefix(3)).lowercased()
      let name = "\(prefix)-\(rep).jpg"
      let renamed = "\(prefix)-\(rep)-r.jpg"
      let seen = (file(name), file(renamed))
      let acted = (
        actingDirectory.appending(path: name, directoryHint: .notDirectory),
        actingDirectory.appending(path: renamed, directoryHint: .notDirectory)
      )
      let cleanup = [seen.0, seen.1, acted.0, acted.1]
      try TrialSupport.remove(cleanup, within: roots)
      defer { try? TrialSupport.remove(cleanup, within: roots) }

      let operations = FileOperations(actor: actor, executable: executable)
      var outcomes: [EventTrials.OperationOutcome] = []
      outcomes.append(
        try EventTrials.observe(
          "creazione", recorder: recorder, targets: [seen.0], timeout: timeout
        ) { try operations.create(acted.0) })
      outcomes.append(
        try EventTrials.observe(
          "rinomina", recorder: recorder, targets: [seen.0, seen.1], timeout: timeout
        ) { try operations.rename(acted.0, to: acted.1) })
      outcomes.append(
        try EventTrials.observe(
          "modifica", recorder: recorder, targets: [seen.1], timeout: timeout
        ) { try operations.modify(acted.1) })
      outcomes.append(
        try EventTrials.observe(
          "eliminazione", recorder: recorder, targets: [seen.1], timeout: timeout
        ) { try operations.delete(acted.1) })

      let summary = EventTrials.summarize(outcomes, rep: rep)
      reps.append(summary)
      print(line(kind.rawValue, rep, EventTrials.operationFields(summary, outcomes)))
    }
    return EventTrial(
      volumeClass: volumeClass.rawValue, trialId: kind.rawValue, manual: false, reps: reps)
  }

  // MARK: - E04

  /// Il percorso osservato dal secondo flusso: il genitore del punto di montaggio. Per
  /// `sync-gdrive`, che vive sul volume dati, è il genitore della cartella `GoogleDrive-*` del File
  /// Provider (`~/Library/CloudStorage`).
  func parentWatchPath(mountPoint: String?) -> String {
    if volumeClass == .syncGDrive {
      var current = root.standardizedFileURL
      while current.fileSystemPath != "/" {
        if current.lastPathComponent.hasPrefix("GoogleDrive-") {
          return current.deletingLastPathComponent().fileSystemPath
        }
        current = current.deletingLastPathComponent()
      }
    }
    let point = mountPoint ?? root.deletingLastPathComponent().fileSystemPath
    return (point as NSString).deletingLastPathComponent
  }

  /// Due registratori, sulla radice e sul genitore del punto di montaggio; un ciclo di
  /// `MountControl` con l'osservazione dei flag dopo lo smontaggio e dopo il rimontaggio; poi una
  /// scrittura attesa sul registratore della radice **già aperto**.
  func unmountRemountTrial(_ count: Int, _ print: (String) -> Void) throws -> EventTrial {
    let trialId = EventTrialKind.unmountRemount.rawValue
    var reps: [EventRep] = []
    for rep in 1...count {
      let (inspection, outcome) = VolumeGuard.verify(classConfig, allowVirtual: allowVirtual)
      if case .refused(let reason) = outcome {
        throw TrialError.guardRefused(volumeClass, reason)
      }
      let parent = parentWatchPath(mountPoint: inspection.mountPoint)
      let rootRecorder = try EventTrials.startedRecorder([root.fileSystemPath])
      defer { rootRecorder.stop() }
      let parentRecorder = try EventTrials.startedRecorder([parent])
      defer { parentRecorder.stop() }

      var remountStart: UInt64 = 0
      let cycle: CycleResult
      do {
        cycle = try MountControl.cycle(
          for: volumeClass, config: config, allowVirtual: allowVirtual,
          betweenPhases: {
            Thread.sleep(forTimeInterval: observationWindow)
            remountStart = EventTrials.uptimeNs()
          })
      } catch MountControlError.notApplicable(let reason) {
        return notApplicable(trialId, reason: reason, print)
      }
      Thread.sleep(forTimeInterval: observationWindow)
      rootRecorder.flush()
      parentRecorder.flush()
      let observedEnd = EventTrials.uptimeNs()
      let phases = Self.phaseFlags(
        root: rootRecorder.events(), parent: parentRecorder.events(), remountStart: remountStart,
        end: observedEnd)

      try prepareDirectory()
      let probe = file("e04-\(rep).txt")
      try TrialSupport.remove([probe], within: roots)
      defer { try? TrialSupport.remove([probe], within: roots) }
      let survival = try EventTrials.observe(
        "sopravvivenza", recorder: rootRecorder, targets: [probe], timeout: timeout
      ) {
        try Data("E04 dopo il rimontaggio\n".utf8).write(to: probe, options: .withoutOverwriting)
      }

      let summary = EventRep(
        rep: rep,
        flags: EventFlags.union([
          phases[EventRep.Phase.rootUnmount.rawValue] ?? [],
          phases[EventRep.Phase.rootRemount.rawValue] ?? [],
        ]),
        parentFlags: EventFlags.union([
          phases[EventRep.Phase.parentUnmount.rawValue] ?? [],
          phases[EventRep.Phase.parentRemount.rawValue] ?? [],
        ]),
        streamSurvivesRemount: survival.delivered,
        note: "smontaggioMs=\(EventTrials.format(cycle.unmountMs)) "
          + "rimontaggioMs=\(EventTrials.format(cycle.remountMs)) "
          + "tentativiSmontaggio=\(cycle.unmountAttempts)"
          + (cycle.driveQuitNote.map { " \($0)" } ?? ""),
        phaseFlags: phases)
      reps.append(summary)
      print(
        line(
          trialId, rep,
          Self.phaseFields(phases) + [
            ("flussoSopravvive", TerminalLine.yesNo(summary.streamSurvivesRemount))
          ]))
    }
    return EventTrial(
      volumeClass: volumeClass.rawValue, trialId: trialId, manual: false, reps: reps)
  }

  /// I flag di ciascun flusso divisi fra smontaggio (dall'avvio del flusso a prima di
  /// `remountStart`) e rimontaggio (da `remountStart` a `end`), con le chiavi di `EventRep.Phase`.
  /// Gli eventi sui marcatori della guardia, che `MountControl.cycle` riesegue dentro entrambe le
  /// fasi, sono esclusi (`EventTrials.flags(of:)`).
  static func phaseFlags(
    root: [RecordedEvent], parent: [RecordedEvent], remountStart: UInt64, end: UInt64
  ) -> [String: [String]] {
    func split(_ events: [RecordedEvent]) -> ([String], [String]) {
      (
        EventTrials.flags(of: events.filter { $0.uptimeNs < remountStart }),
        EventTrials.flags(
          of: events.filter { $0.uptimeNs >= remountStart && $0.uptimeNs <= end })
      )
    }
    let (rootUnmount, rootRemount) = split(root)
    let (parentUnmount, parentRemount) = split(parent)
    return [
      EventRep.Phase.rootUnmount.rawValue: rootUnmount,
      EventRep.Phase.rootRemount.rawValue: rootRemount,
      EventRep.Phase.parentUnmount.rawValue: parentUnmount,
      EventRep.Phase.parentRemount.rawValue: parentRemount,
    ]
  }

  /// I campi `PROVA` dei flag per fase.
  static func phaseFields(_ phases: [String: [String]]) -> [(String, String)] {
    [
      ("flagSmontaggio", EventRep.Phase.rootUnmount),
      ("flagRimontaggio", EventRep.Phase.rootRemount),
      ("flagGenitoreSmontaggio", EventRep.Phase.parentUnmount),
      ("flagGenitoreRimontaggio", EventRep.Phase.parentRemount),
    ].map { ($0.0, EventFlags.terminalValue(phases[$0.1.rawValue] ?? [])) }
  }

  // MARK: - E05

  /// Si salvano l'UUID dell'archivio e l'ultimo id dopo una scrittura; si ferma il flusso; si fanno
  /// 3 modifiche (con un ciclo di `MountControl` prima, per esterni e SMB); dopo
  /// `EventTrials.persistedSettle` si riproduce da quell'id fino a `HistoryDone`, al più 30 s.
  /// `replayed` conta le modifiche arrivate prima di `HistoryDone`.
  func persistedIdTrial(_ count: Int, _ print: (String) -> Void) throws -> EventTrial {
    let trialId = EventTrialKind.persistedId.rawValue
    let cycles = volumeClass.isExternal || volumeClass == .networkSMB
    var reps: [EventRep] = []
    for rep in 1...count {
      try prepareDirectory()
      let base = file("e05-\(rep)-base.txt")
      let changes = (1...EventTrials.persistedChanges).map { file("e05-\(rep)-\($0).txt") }
      try TrialSupport.remove([base] + changes, within: roots)
      defer { try? TrialSupport.remove([base] + changes, within: roots) }

      let recorder = try EventTrials.startedRecorder([root.fileSystemPath])
      defer { recorder.stop() }
      let written = try EventTrials.observe(
        "base", recorder: recorder, targets: [base], timeout: timeout
      ) { try Data("E05 base\n".utf8).write(to: base, options: .withoutOverwriting) }
      recorder.flush()
      let savedId = recorder.lastEventId
      let uuidBefore = EventRecorder.storeUUID(forPath: root.fileSystemPath)
      // Il flusso si ferma prima del ciclo; il `defer` copre i percorsi d'errore.
      recorder.stop()

      if cycles {
        _ = try MountControl.cycle(for: volumeClass, config: config, allowVirtual: allowVirtual)
      }
      for (index, change) in changes.enumerated() {
        try Data("E05 modifica \(index + 1)\n".utf8).write(to: change, options: .withoutOverwriting)
      }

      Thread.sleep(forTimeInterval: EventTrials.persistedSettle)
      let replay = try EventTrials.startedRecorder([root.fileSystemPath], sinceWhen: savedId)
      defer { replay.stop() }
      let (events, historyDone) = EventTrials.replayUntilHistoryDone(
        replay, timeout: EventTrials.historyTimeout)
      Thread.sleep(forTimeInterval: EventTrials.lateWindow)
      let late = Array(replay.events().dropFirst(events.count))
      replay.stop()
      let matchers = changes.map { EventTrials.PathMatcher([$0]) }
      let replayed = matchers.filter { matcher in events.contains(where: matcher.matches) }.count
      let replayedLate = matchers.filter { matcher in
        !events.contains(where: matcher.matches) && late.contains(where: matcher.matches)
      }.count
      let uuidAfter = EventRecorder.storeUUID(forPath: root.fileSystemPath)

      let summary = EventRep(
        rep: rep, flags: EventTrials.flags(of: events), storeUUIDBefore: uuidBefore,
        storeUUIDAfter: uuidAfter, replayed: replayed, expected: EventTrials.persistedChanges,
        note: "ciclo=\(TerminalLine.yesNo(cycles)) historyDone=\(TerminalLine.yesNo(historyDone)) "
          + "dopoHistoryDone=\(replayedLate) idSalvato=\(savedId) "
          + "baseConsegnata=\(TerminalLine.yesNo(written.delivered))")
      reps.append(summary)
      print(
        line(
          trialId, rep,
          [
            ("ciclo", TerminalLine.yesNo(cycles)),
            ("replayed", "\(replayed)"),
            ("expected", "\(EventTrials.persistedChanges)"),
            ("historyDone", TerminalLine.yesNo(historyDone)),
            ("uuidInvariato", TerminalLine.yesNo(uuidBefore != nil && uuidBefore == uuidAfter)),
            ("flag", EventFlags.terminalValue(summary.flags)),
          ]))
    }
    return EventTrial(
      volumeClass: volumeClass.rawValue, trialId: trialId, manual: false, reps: reps)
  }

  // MARK: - E06

  /// H1: riproduzione da `sinceWhen = 1` sulla radice fino a `HistoryDone`, al più 30 s. Su SMB
  /// anche H3: l'archivio FSEvents (assente se l'UUID è nullo) con i flag di H1.
  func historyTrials(_ count: Int, _ print: (String) -> Void) throws -> [EventTrial] {
    var h1: [EventRep] = []
    for rep in 1...count {
      let uuid = EventRecorder.storeUUID(forPath: root.fileSystemPath)
      let recorder = try EventTrials.startedRecorder([root.fileSystemPath], sinceWhen: 1)
      defer { recorder.stop() }
      let (events, historyDone) = EventTrials.replayUntilHistoryDone(
        recorder, timeout: EventTrials.historyTimeout)
      recorder.stop()
      let summary = EventRep(
        rep: rep, flags: EventTrials.flags(of: events), storeUUIDBefore: uuid,
        note: "historyDone=\(TerminalLine.yesNo(historyDone)) eventi=\(events.count)")
      h1.append(summary)
      print(
        line(
          EventTrials.historyH1, rep,
          [
            ("historyDone", TerminalLine.yesNo(historyDone)),
            ("eventi", "\(events.count)"),
            ("archivio", uuid ?? "assente"),
            ("flag", EventFlags.terminalValue(summary.flags)),
          ]))
    }
    var trials = [
      EventTrial(
        volumeClass: volumeClass.rawValue, trialId: EventTrials.historyH1, manual: false, reps: h1)
    ]
    guard volumeClass == .networkSMB else { return trials }

    let h3 = h1.map { source in
      EventRep(
        rep: source.rep, flags: source.flags, storeUUIDBefore: source.storeUUIDBefore,
        note: source.storeUUIDBefore == nil ? "archivio assente" : "archivio presente")
    }
    for rep in h3 {
      print(
        line(
          EventTrials.historyH3, rep.rep,
          [
            ("archivio", rep.storeUUIDBefore ?? "assente"),
            ("flag", EventFlags.terminalValue(rep.flags)),
          ]))
    }
    trials.append(
      EventTrial(
        volumeClass: volumeClass.rawValue, trialId: EventTrials.historyH3, manual: false, reps: h3))
    return trials
  }

  // MARK: - E07

  /// Rinomina ed eliminazione, dal banco, di una copia della fixture con `UF_TRACKED`.
  func trackedTrial(_ count: Int, _ print: (String) -> Void) throws -> EventTrial {
    let trialId = EventTrialKind.trackedRename.rawValue
    try prepareDirectory()
    let recorder = try EventTrials.startedRecorder([root.fileSystemPath])
    defer { recorder.stop() }
    var reps: [EventRep] = []
    for rep in 1...count {
      let original = file("e07-\(rep).jpg")
      let renamed = file("e07-\(rep)-r.jpg")
      try TrialSupport.remove([original, renamed], within: roots)
      defer { try? TrialSupport.remove([original, renamed], within: roots) }

      let tracked = try IdentitySample.prepareTrackedCopy(
        from: TrialSupport.fixtureImage, to: original)
      _ = recorder.waitFor(timeout: timeout) { EventTrials.PathMatcher([original]).matches($0) }
      Thread.sleep(forTimeInterval: 0.1)

      let outcomes = [
        try EventTrials.observe(
          "rinomina", recorder: recorder, targets: [original, renamed], timeout: timeout
        ) { try FileManager.default.moveItem(at: original, to: renamed) },
        try EventTrials.observe(
          "eliminazione", recorder: recorder, targets: [renamed], timeout: timeout
        ) { try FileManager.default.removeItem(at: renamed) },
      ]
      let summary = EventTrials.summarize(
        outcomes, rep: rep, note: "UF_TRACKED=\(TerminalLine.yesNo(tracked))")
      reps.append(summary)
      print(
        line(
          trialId, rep,
          EventTrials.operationFields(summary, outcomes) + [
            ("UF_TRACKED", TerminalLine.yesNo(tracked))
          ]))
    }
    return EventTrial(
      volumeClass: volumeClass.rawValue, trialId: trialId, manual: false, reps: reps)
  }
}

/// Le quattro operazioni di E01–E03, eseguite dal banco o dal processo figlio.
struct FileOperations {
  let actor: EventBench.Actor
  let executable: String

  /// Crea il file con il contenuto della fixture: `open(O_CREAT|O_EXCL)` e scrittura dal banco,
  /// `copyfile` dal processo figlio.
  func create(_ url: URL) throws {
    if actor == .child {
      try ExternalOp.copy.invoke(
        [TrialSupport.fixtureImage.fileSystemPath, url.fileSystemPath], executable: executable)
    } else {
      try Data(contentsOf: TrialSupport.fixtureImage).write(to: url, options: .withoutOverwriting)
    }
  }

  /// `rename(2)`.
  func rename(_ source: URL, to destination: URL) throws {
    if actor == .child {
      try ExternalOp.rename.invoke(
        [source.fileSystemPath, destination.fileSystemPath], executable: executable)
    } else {
      try ExternalOp.rename.perform([source.fileSystemPath, destination.fileSystemPath])
    }
  }

  /// Accoda 16 byte con `open(O_WRONLY|O_APPEND)`.
  func modify(_ url: URL) throws {
    if actor == .child {
      try ExternalOp.modifyInPlace.invoke([url.fileSystemPath], executable: executable)
    } else {
      try ExternalOp.modifyInPlace.perform([url.fileSystemPath])
    }
  }

  /// `unlink`.
  func delete(_ url: URL) throws {
    if actor == .child {
      try ExternalOp.delete.invoke([url.fileSystemPath], executable: executable)
    } else {
      try ExternalOp.delete.perform([url.fileSystemPath])
    }
  }
}
