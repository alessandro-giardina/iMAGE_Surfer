import Darwin
import Foundation

/// L'esito di `unplug-cycle`: la prova sugli eventi e le celle d'identità dello scenario A5.
public struct UnplugResult: Sendable, Equatable {
  public var events: EventTrial
  public var identity: [IdentityCell]

  public init(events: EventTrial, identity: [IdentityCell]) {
    self.events = events
    self.identity = identity
  }
}

/// Le prove manuali sugli eventi, eseguite con il revisore: ogni azione richiesta si stampa su una
/// riga `AZIONE: …`, e il banco attende l'effetto osservandolo, con una scadenza.
///
/// - `remote-change`: rinomina nel sito web di Google Drive (`E03-other-client`, manuale);
/// - `unplug-cycle`: estrazione del disco USB senza espulsione e ricollegamento
///   (`E04-unmount-remount`, manuale, e le celle d'identità di `A5-unplug`);
/// - `erase-history`: cancellazione della partizione esterna (`E06-H2`), distruttiva, protetta
///   dall'opzione esplicita e dalla guardia riverificata subito prima di `diskutil eraseVolume`.
public enum ManualTrials {
  /// L'opzione senza la quale `erase-history` esce con 2 senza alcuna azione.
  public static let eraseOption = "--consenti-cancellazione"
  /// Attesa dell'evento dopo un'azione del revisore, e dell'estrazione del disco.
  public static let actionTimeout: TimeInterval = 120
  /// Attesa del ricollegamento del disco.
  public static let replugTimeout: TimeInterval = 180
  /// Attesa del caricamento su Drive prima di chiedere conferma al revisore.
  public static let uploadTimeout: TimeInterval = 120
  /// Scadenza di `diskutil eraseVolume`.
  public static let eraseTimeout: TimeInterval = 120
  /// Il motivo stampato accanto alla latenza delle prove manuali.
  public static let upperBoundNote = "latenza dalla stampa dell'azione: limite superiore"

  // MARK: - remote-change

  /// `remote-change --class sync-gdrive`: per ogni ripetizione crea `events/remote-<n>.jpg`, ne
  /// attende il caricamento, chiede la rinomina nel sito web di Google Drive e attende fino a
  /// 120 s l'evento sul nuovo nome. La latenza parte dalla stampa dell'azione: è un limite
  /// superiore.
  ///
  /// - Parameter waitForEnter: chiamata quando il caricamento non si può osservare, dopo aver
  ///   chiesto al revisore di confermarlo con Invio.
  /// - Throws: `TrialError` se `sync-gdrive` non è configurata o la guardia rifiuta.
  public static func remoteChange(
    config: VolumeConfig, repetitions: Int,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment,
    actionTimeout: TimeInterval = actionTimeout,
    waitForEnter: () -> Void, print: (String) -> Void
  ) throws -> EventTrial {
    let volumeClass = VolumeClass.syncGDrive
    let classConfig = try TrialSupport.verifiedConfig(
      volumeClass, config: config, allowVirtual: allowVirtual)
    let root = classConfig.rootURL
    let directory = root.appending(path: "events", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let recorder = try EventTrials.startedRecorder([root.fileSystemPath])
    defer { recorder.stop() }

    let trialId = EventTrialKind.otherClient.rawValue
    var reps: [EventRep] = []
    for rep in 1...max(repetitions, 1) {
      let original = directory.appending(path: "remote-\(rep).jpg", directoryHint: .notDirectory)
      let renamed = directory.appending(
        path: "remote-\(rep)-web.jpg", directoryHint: .notDirectory)
      try TrialSupport.remove([original, renamed], within: [root])
      defer { try? TrialSupport.remove([original, renamed], within: [root]) }
      try FileManager.default.copyItem(at: TrialSupport.fixtureImage, to: original)

      let uploaded = waitForUpload(original, timeout: uploadTimeout)
      if uploaded != true {
        print(
          "AZIONE: attendi che \(classConfig.volumeClass.rootName)/events/\(original.lastPathComponent)"
            + " risulti caricato su Google Drive, poi premi Invio")
        waitForEnter()
      }

      recorder.flush()
      let baseline = EventTrials.highestEventId(recorder)
      let matcher = EventTrials.PathMatcher([renamed])
      let matching: (RecordedEvent) -> Bool = { $0.eventId > baseline && matcher.matches($0) }
      print(
        "AZIONE: nel sito web di Google Drive rinomina \(volumeClass.rootName)/events/"
          + "\(original.lastPathComponent) in \(renamed.lastPathComponent)")
      let asked = EventTrials.uptimeNs()
      let event = recorder.waitFor(timeout: actionTimeout, where: matching)
      recorder.flush()
      let latency = event.map { $0.uptimeNs > asked ? Double($0.uptimeNs - asked) / 1e6 : 0 }
      let summary = EventRep(
        rep: rep, delivered: event != nil, latencyMs: latency,
        flags: EventTrials.flags(of: recorder.events().filter(matching)),
        note: "\(upperBoundNote) caricamento="
          + (uploaded.map { $0 ? "osservato" : "confermato" } ?? "confermato"))
      reps.append(summary)
      print(
        TerminalLine.prova(
          volumeClass: volumeClass.rawValue, trial: trialId, rep: rep,
          fields: [
            ("consegnato", TerminalLine.yesNo(summary.delivered)),
            ("latenzaMs", latency.map(EventTrials.format) ?? TerminalLine.missing),
            ("flag", EventFlags.terminalValue(summary.flags)),
            ("manuale", "sì"),
          ]))
    }
    return EventTrial(
      volumeClass: volumeClass.rawValue, trialId: trialId, manual: true, reps: reps)
  }

  /// Attende che `ubiquitousItemIsUploadedKey` sia vero, al più `timeout` secondi.
  ///
  /// - Returns: `true` se il caricamento è osservato; `false` se la chiave risponde ma resta falsa
  ///   alla scadenza; `nil` se la chiave non risponde.
  static func waitForUpload(_ url: URL, timeout: TimeInterval) -> Bool? {
    let deadline = Date().addingTimeInterval(timeout)
    while true {
      var fresh = URL(filePath: url.fileSystemPath, directoryHint: .notDirectory)
      fresh.removeAllCachedResourceValues()
      guard
        let uploaded = try? fresh.resourceValues(forKeys: [.ubiquitousItemIsUploadedKey])
          .ubiquitousItemIsUploaded
      else { return nil }
      if uploaded { return true }
      guard Date() < deadline else { return false }
      Thread.sleep(forTimeInterval: 1)
    }
  }

  // MARK: - unplug-cycle

  /// `unplug-cycle --class external-apfs|external-exfat`: per ogni ripetizione prepara due
  /// registratori (radice e genitore del punto di montaggio, cioè `/Volumes`) e un file con
  /// `UF_TRACKED`, campionato con il suo bookmark; chiede l'estrazione senza espulsione e attende
  /// fino a 120 s che il punto di montaggio sparisca; osserva i flag per `observationWindow`;
  /// chiede il ricollegamento e attende fino a 180 s che la radice ricompaia; osserva di nuovo;
  /// riverifica la guardia; valuta le primitive (scenario `A5-unplug`) e se il flusso già aperto
  /// consegna ancora un evento.
  ///
  /// - Throws: `TrialError` se la classe non è esterna, non è configurata o la guardia rifiuta;
  ///   `MountControlError.failed` se il disco non viene estratto o ricollegato in tempo.
  public static func unplugCycle(
    volumeClass: VolumeClass, config: VolumeConfig, repetitions: Int,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment,
    observationWindow: TimeInterval = EventTrials.observationWindow,
    print: (String) -> Void
  ) throws -> UnplugResult {
    guard volumeClass.isExternal else {
      throw TrialError.guardRefused(volumeClass, "unplug-cycle vale solo per le classi esterne")
    }
    let classConfig = try TrialSupport.verifiedConfig(
      volumeClass, config: config, allowVirtual: allowVirtual)
    let root = classConfig.rootURL
    let directory = root.appending(path: "unplug", directoryHint: .isDirectory)
    let trialId = EventTrialKind.unmountRemount.rawValue
    let timeout = EventTrials.eventTimeout(for: volumeClass)

    var reps: [EventRep] = []
    var verdicts: [Primitive: [Verdict]] = [:]
    for rep in 1...max(repetitions, 1) {
      let (inspection, outcome) = VolumeGuard.verify(classConfig, allowVirtual: allowVirtual)
      if case .refused(let reason) = outcome {
        throw TrialError.guardRefused(volumeClass, reason)
      }
      guard let mountPoint = inspection.mountPoint else {
        throw MountControlError.failed("punto di montaggio di \(classConfig.root) non letto")
      }
      let parent = (mountPoint as NSString).deletingLastPathComponent
      let tracked = directory.appending(path: "unplug-\(rep).jpg", directoryHint: .notDirectory)
      // La sonda del flusso sta nella radice, che la guardia ha appena verificato: un'estrazione
      // senza espulsione può perdere `unplug/` se non è sul disco, e la sonda non deve dipenderne.
      let probe = root.appending(path: "unplug-\(rep)-dopo.txt", directoryHint: .notDirectory)
      try TrialSupport.remove([tracked, probe], within: [root])
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try IdentitySample.prepareTrackedCopy(from: TrialSupport.fixtureImage, to: tracked)
      let before = IdentitySample.capture(tracked)
      let bookmark = try? IdentitySample.bookmark(for: tracked)
      // A5 chiede se l'identità di un file **già sul disco** sopravvive all'estrazione, non se
      // una scrittura in cache sopravvive: file, cartella e radice si portano sul supporto con
      // `F_FULLFSYNC` prima di chiedere l'estrazione.
      let persisted = fullSync([tracked, directory, root])

      let rootRecorder = try EventTrials.startedRecorder([root.fileSystemPath])
      defer { rootRecorder.stop() }
      let parentRecorder = try EventTrials.startedRecorder([parent])
      defer { parentRecorder.stop() }

      print("AZIONE: estrai il disco USB SENZA espellerlo")
      try MountControl.waitUntil(timeout: actionTimeout, what: "estrazione del disco") {
        !MountControl.isMountPoint(mountPoint)
      }
      Thread.sleep(forTimeInterval: observationWindow)
      let remountStart = EventTrials.uptimeNs()
      print("AZIONE: ricollega il disco")
      try MountControl.waitUntil(timeout: replugTimeout, what: "ricollegamento del disco") {
        MountControl.isMountPoint(mountPoint)
          && VolumeInspector.isReadableDirectory(root.fileSystemPath)
      }
      Thread.sleep(forTimeInterval: observationWindow)
      rootRecorder.flush()
      parentRecorder.flush()
      let phases = EventBench.phaseFlags(
        root: rootRecorder.events(), parent: parentRecorder.events(), remountStart: remountStart,
        end: EventTrials.uptimeNs())

      let (_, afterOutcome) = VolumeGuard.verify(classConfig, allowVirtual: allowVirtual)
      if case .refused(let reason) = afterOutcome {
        throw TrialError.guardRefused(volumeClass, "dopo il ricollegamento: \(reason)")
      }
      let identity = TrialSupport.evaluateAll(
        before: before, expected: tracked, bookmark: bookmark)
      for primitive in Primitive.allCases {
        let verdict = identity[primitive]!
        verdicts[primitive, default: []].append(
          Verdict(rep: rep, outcome: verdict.outcome, reason: verdict.reason))
      }

      let fileAfter = FileManager.default.fileExists(atPath: tracked.fileSystemPath)
      let survival = try EventTrials.observe(
        "sopravvivenza", recorder: rootRecorder, targets: [probe], timeout: timeout
      ) { try Data("dopo il ricollegamento\n".utf8).write(to: probe, options: .withoutOverwriting) }
      try? TrialSupport.remove([tracked, probe], within: [root])
      let note = unplugNote(persisted: persisted, fileAfter: fileAfter)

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
        streamSurvivesRemount: survival.delivered, note: note,
        phaseFlags: phases)
      reps.append(summary)
      print(
        TerminalLine.prova(
          volumeClass: volumeClass.rawValue, trial: trialId, rep: rep,
          fields: EventBench.phaseFields(phases) + [
            ("flussoSopravvive", TerminalLine.yesNo(summary.streamSurvivesRemount)),
            ("persistito", TerminalLine.yesNo(persisted)),
            ("fileDopo", TerminalLine.yesNo(fileAfter)),
            ("manuale", "sì"),
          ]))
      print(
        TerminalLine.prova(
          volumeClass: volumeClass.rawValue, trial: Scenario.unplug.rawValue, rep: rep,
          fields: Primitive.allCases.map { ($0.rawValue, identity[$0]!.outcome.rawValue) }))
    }
    return UnplugResult(
      events: EventTrial(
        volumeClass: volumeClass.rawValue, trialId: trialId, manual: true, reps: reps),
      identity: Primitive.allCases.map {
        IdentityCell(
          volumeClass: volumeClass.rawValue, primitive: $0, scenario: .unplug,
          verdicts: verdicts[$0] ?? [])
      })
  }

  /// Porta sul supporto i percorsi dati con `fcntl(F_FULLFSYNC)`, nell'ordine: file, cartella,
  /// radice.
  ///
  /// - Returns: vero se ogni percorso si è aperto e sincronizzato.
  static func fullSync(_ urls: [URL]) -> Bool {
    var allSynced = true
    for url in urls {
      let descriptor = open(url.fileSystemPath, O_RDONLY)
      guard descriptor >= 0 else {
        allSynced = false
        continue
      }
      if fcntl(descriptor, F_FULLFSYNC) != 0 { allSynced = false }
      close(descriptor)
    }
    return allSynced
  }

  /// La nota di una ripetizione di `unplug-cycle`: se il file era sul supporto prima
  /// dell'estrazione e se esiste dopo il ricollegamento.
  static func unplugNote(persisted: Bool, fileAfter: Bool) -> String {
    "estrazione senza espulsione; persistito=\(persisted ? "F_FULLFSYNC" : "no");"
      + " fileDopo=\(fileAfter ? "sì" : "no")"
  }

  // MARK: - erase-history

  /// `erase-history --class external-apfs|external-exfat --consenti-cancellazione`: scrive un
  /// file e salva l'UUID dell'archivio e l'ultimo id; **riverifica la guardia**, poi esegue
  /// `diskutil eraseVolume <APFS|ExFAT> <nome atteso> <DeviceIdentifier>` e ricrea la radice;
  /// riproduce dall'id salvato fino a `HistoryDone`, al più 30 s.
  ///
  /// La guardia riverificata deve accettare il volume con il nome atteso della classe
  /// (`VolumeClass.expectedVolumeName`), il formato atteso e un disco fisico esterno (o, solo con
  /// l'eccezione dei test, un'immagine disco). Se `diskutil` rimonta il volume sotto `/Volumes`
  /// mentre il punto di montaggio originale era altrove (le immagini dei test), lo si rimonta sul
  /// punto originale.
  ///
  /// - Parameter allowErase: deve essere vero (l'opzione `--consenti-cancellazione`); altrimenti
  ///   la funzione lancia prima di toccare qualunque cosa.
  /// - Throws: `TrialError` se l'opzione manca, la classe non è esterna o non è configurata, o la
  ///   guardia rifiuta; `MountControlError.failed` se `diskutil` fallisce.
  public static func eraseHistory(
    volumeClass: VolumeClass, config: VolumeConfig, allowErase: Bool,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment,
    print: (String) -> Void
  ) throws -> EventTrial {
    guard allowErase else {
      throw TrialError.guardRefused(volumeClass, "serve \(eraseOption)")
    }
    guard volumeClass.isExternal, let volumeName = volumeClass.expectedVolumeName else {
      throw TrialError.guardRefused(volumeClass, "erase-history vale solo per le classi esterne")
    }
    let classConfig = try TrialSupport.verifiedConfig(
      volumeClass, config: config, allowVirtual: allowVirtual)
    let root = classConfig.rootURL
    let directory = root.appending(path: "events", directoryHint: .isDirectory)
    let base = directory.appending(path: "erase-base.txt", directoryHint: .notDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try TrialSupport.remove([base], within: [root])

    let recorder = try EventTrials.startedRecorder([root.fileSystemPath])
    defer { recorder.stop() }
    let written = try EventTrials.observe(
      "base", recorder: recorder, targets: [base],
      timeout: EventTrials.eventTimeout(for: volumeClass)
    ) { try Data("E06-H2 prima della cancellazione\n".utf8).write(to: base) }
    recorder.flush()
    let savedId = recorder.lastEventId
    let uuidBefore = EventRecorder.storeUUID(forPath: root.fileSystemPath)
    // Il flusso si ferma prima della cancellazione; il `defer` copre i percorsi d'errore.
    recorder.stop()

    // La guardia si riverifica subito prima della cancellazione.
    let (inspection, outcome) = VolumeGuard.verify(classConfig, allowVirtual: allowVirtual)
    if case .refused(let reason) = outcome {
      throw TrialError.guardRefused(volumeClass, "prima della cancellazione: \(reason)")
    }
    guard inspection.volumeName == volumeName, let device = inspection.deviceIdentifier,
      let mountPoint = inspection.mountPoint
    else {
      throw TrialError.guardRefused(volumeClass, "volume o DeviceIdentifier non verificati")
    }
    let format = volumeClass == .externalAPFS ? "APFS" : "ExFAT"
    print("CANCELLAZIONE \(volumeClass.rawValue) \(device) \(format) \(volumeName)")
    do {
      try ProcessRunner.runChecked(
        MountControl.diskutil, ["eraseVolume", format, volumeName, device], timeout: eraseTimeout)
    } catch {
      throw MountControlError.failed("diskutil eraseVolume: \(error.localizedDescription)")
    }
    try remountAfterErase(device: device, at: mountPoint)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let (after, afterOutcome) = VolumeGuard.verify(classConfig, allowVirtual: allowVirtual)
    if case .refused(let reason) = afterOutcome {
      throw TrialError.guardRefused(volumeClass, "dopo la cancellazione: \(reason)")
    }
    let uuidAfter = EventRecorder.storeUUID(forPath: root.fileSystemPath)

    let replay = try EventTrials.startedRecorder([root.fileSystemPath], sinceWhen: savedId)
    defer { replay.stop() }
    let (events, historyDone) = EventTrials.replayUntilHistoryDone(
      replay, timeout: EventTrials.historyTimeout)
    replay.stop()

    let summary = EventRep(
      rep: 1, flags: EventTrials.flags(of: events), storeUUIDBefore: uuidBefore,
      storeUUIDAfter: uuidAfter, replayed: events.filter { !$0.isHistoryDone }.count,
      note: "historyDone=\(TerminalLine.yesNo(historyDone)) idSalvato=\(savedId) "
        + "baseConsegnata=\(TerminalLine.yesNo(written.delivered)) "
        + "volumePrima=\(inspection.facts.volumeUUID ?? TerminalLine.missing) "
        + "volumeDopo=\(after.facts.volumeUUID ?? TerminalLine.missing)")
    print(
      TerminalLine.prova(
        volumeClass: volumeClass.rawValue, trial: EventTrials.historyH2, rep: 1,
        fields: [
          ("historyDone", TerminalLine.yesNo(historyDone)),
          ("eventi", "\(summary.replayed ?? 0)"),
          ("archivioPrima", uuidBefore ?? "assente"),
          ("archivioDopo", uuidAfter ?? "assente"),
          ("flag", EventFlags.terminalValue(summary.flags)),
          ("manuale", "sì"),
        ]))
    return EventTrial(
      volumeClass: volumeClass.rawValue, trialId: EventTrials.historyH2, manual: true,
      reps: [summary])
  }

  /// Dopo `eraseVolume`, attende che `device` sia montato e, se non lo è su `mountPoint`, lo
  /// smonta e lo rimonta lì (solo fuori da `/Volumes`: è il caso delle immagini dei test).
  static func remountAfterErase(device: String, at mountPoint: String) throws {
    var current: String?
    try MountControl.waitUntil(timeout: MountControl.rootReadableTimeout, what: "\(device) montato")
    {
      current = VolumeInspector.diskInfo(device)?["MountPoint"] as? String
      return current?.isEmpty == false
    }
    guard let current, VolumeGuard.canonicalPath(current) != VolumeGuard.canonicalPath(mountPoint)
    else { return }
    guard !mountPoint.hasPrefix("/Volumes/") else {
      throw MountControlError.failed(
        "\(device) rimontato su \(current) invece di \(mountPoint): riconfigura la classe")
    }
    _ = try MountControl.unmountWithRetry(current)
    try MountControl.mountExternal(device: device, at: mountPoint)
    try MountControl.waitUntil(
      timeout: MountControl.rootReadableTimeout, what: "\(mountPoint) leggibile"
    ) { VolumeInspector.isReadableDirectory(mountPoint) }
  }
}
