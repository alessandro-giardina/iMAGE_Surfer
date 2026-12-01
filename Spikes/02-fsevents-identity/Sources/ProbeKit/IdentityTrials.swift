import Foundation

/// Errori delle prove di identità e della matrice.
public enum TrialError: Error, Equatable, CustomStringConvertible, LocalizedError {
  /// La classe non è configurata in `volumes.json`.
  case notConfigured(VolumeClass)
  /// La guardia della classe rifiuta il volume: nessun file è stato creato.
  case guardRefused(VolumeClass, String)
  /// Un percorso da rimuovere non sta sotto una radice di prova: non si tocca.
  case outsideRoots(String)

  public var description: String {
    switch self {
    case .notConfigured(let volumeClass): "classe \(volumeClass.rawValue) non configurata"
    case .guardRefused(let volumeClass, let reason):
      "guardia di \(volumeClass.rawValue): \(reason)"
    case .outsideRoots(let path): "\(path) è fuori dalle radici di prova: non si rimuove"
    }
  }

  public var errorDescription: String? { description }
}

/// La classe di destinazione dello spostamento «tra volumi» (A3, M07, M10), oppure il motivo per
/// cui le prove che la usano sono `non-applicabile`.
public enum CrossVolumeTarget: Sendable, Equatable {
  /// Il motivo quando la classe di destinazione non è in `volumes.json`.
  public static let notConfiguredReason = "volume di destinazione non configurato"

  /// La destinazione è configurata e la sua guardia la accetta.
  case ready(ClassConfig, VolumeInspection, testOnly: Bool)
  /// Le prove che la usano sono `non-applicabile`, con questo motivo.
  case unavailable(String)

  /// La destinazione di `volumeClass` (`VolumeClass.crossVolumeTarget`), con la sua guardia.
  public static func resolve(
    for volumeClass: VolumeClass, config: VolumeConfig,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment
  ) -> CrossVolumeTarget {
    guard let target = config[volumeClass.crossVolumeTarget] else {
      return .unavailable(notConfiguredReason)
    }
    let (inspection, outcome) = VolumeGuard.verify(target, allowVirtual: allowVirtual)
    if case .refused(let reason) = outcome {
      return .unavailable("volume di destinazione rifiutato dalla guardia: \(reason)")
    }
    return .ready(target, inspection, testOnly: outcome.testOnly)
  }

  /// La radice di prova della destinazione, se pronta.
  public var rootURL: URL? {
    if case .ready(let config, _, _) = self { return config.rootURL }
    return nil
  }

  /// I fatti del volume di destinazione, se pronta.
  public var facts: VolumeFacts? {
    if case .ready(_, let inspection, _) = self { return inspection.facts }
    return nil
  }

  /// Vero se la destinazione è accettata solo per l'eccezione dei test.
  public var testOnly: Bool {
    if case .ready(_, _, let testOnly) = self { return testOnly }
    return false
  }
}

/// Le prove delle primitive di identità (AC-2): scenari A1–A4 sulle cinque primitive, eseguiti
/// **dal processo del banco**. A5 è manuale e non sta qui.
public enum IdentityTrials {
  /// Gli scenari automatici, nell'ordine di esecuzione.
  public static let automaticScenarios: [Scenario] = [
    .rename, .moveSameVolume, .moveCrossVolume, .unmountRemount,
  ]
  /// Per `sync-gdrive`: l'attesa di assestamento del File Provider prima del secondo campione.
  public static let driveSettleInterval: TimeInterval = 15

  /// Esegue gli scenari sulla classe, `repetitions` volte ciascuno, e stampa una riga `PROVA` per
  /// ripetizione con l'esito delle cinque primitive.
  ///
  /// Per ogni scenario e ripetizione crea `identity/id-<scenario>-<n>.jpg` con `UF_TRACKED`, prende
  /// il campione e il bookmark, esegue lo scenario, valuta le primitive e rimuove i file, sotto le
  /// sole radici di prova. Le celle sono `non-applicabile`, con il motivo, se la destinazione di A3
  /// manca o se `MountControl` dice che A4 non si applica alla classe.
  ///
  /// - Parameters:
  ///   - scenarios: un sottoinsieme degli scenari automatici, per i test.
  ///   - driveSettle: l'attesa fra i due campioni «dopo» di `sync-gdrive`.
  ///   - print: riceve ogni riga `PROVA`.
  /// - Returns: una cella per scenario × primitiva, con un verdetto per ripetizione.
  /// - Throws: `TrialError` se la classe non è configurata o la guardia rifiuta; l'errore di un
  ///   passo che fallisce (copia, spostamento, ciclo di `MountControl` non riuscito).
  public static func run(
    volumeClass: VolumeClass, config: VolumeConfig, repetitions: Int,
    scenarios: [Scenario] = automaticScenarios,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment,
    driveSettle: TimeInterval = driveSettleInterval,
    print: (String) -> Void
  ) throws -> [IdentityCell] {
    let classConfig = try TrialSupport.verifiedConfig(
      volumeClass, config: config, allowVirtual: allowVirtual)
    let target = CrossVolumeTarget.resolve(
      for: volumeClass, config: config, allowVirtual: allowVirtual)
    let root = classConfig.rootURL
    let roots = [root] + (target.rootURL.map { [$0] } ?? [])
    let directory = root.appending(path: "identity", directoryHint: .isDirectory)

    var cells: [IdentityCell] = []
    for scenario in scenarios {
      var verdicts: [Primitive: [Verdict]] = [:]
      for rep in 1...max(repetitions, 1) {
        let outcome = try runOne(
          scenario, rep: rep, volumeClass: volumeClass, config: config, directory: directory,
          target: target, roots: roots, allowVirtual: allowVirtual, driveSettle: driveSettle)
        for primitive in Primitive.allCases {
          verdicts[primitive, default: []].append(outcome[primitive]!)
        }
        print(
          TerminalLine.prova(
            volumeClass: volumeClass.rawValue, trial: scenario.rawValue, rep: rep,
            fields: Primitive.allCases.map { ($0.rawValue, outcome[$0]!.outcome.rawValue) }))
      }
      for primitive in Primitive.allCases {
        cells.append(
          IdentityCell(
            volumeClass: volumeClass.rawValue, primitive: primitive, scenario: scenario,
            verdicts: verdicts[primitive] ?? []))
      }
    }
    return cells
  }

  /// Una ripetizione di uno scenario: il verdetto di ogni primitiva.
  static func runOne(
    _ scenario: Scenario, rep: Int, volumeClass: VolumeClass, config: VolumeConfig,
    directory: URL, target: CrossVolumeTarget, roots: [URL], allowVirtual: Bool,
    driveSettle: TimeInterval
  ) throws -> [Primitive: Verdict] {
    let name = "id-\(scenario.rawValue)-\(rep)"
    let original = directory.appending(path: "\(name).jpg", directoryHint: .notDirectory)
    let expected: URL
    switch scenario {
    case .rename:
      expected = directory.appending(path: "\(name)-r.jpg", directoryHint: .notDirectory)
    case .moveSameVolume:
      expected = directory.appending(path: "altra/\(name).jpg", directoryHint: .notDirectory)
    case .moveCrossVolume:
      guard let targetRoot = target.rootURL else {
        return TrialSupport.notApplicable(rep: rep, reason: unavailableReason(target))
      }
      expected = targetRoot.appending(
        path: "identity-in/\(name).jpg", directoryHint: .notDirectory)
    case .unmountRemount:
      expected = original
    case .unplug:
      return TrialSupport.notApplicable(rep: rep, reason: "A5-unplug è una prova manuale")
    }

    try TrialSupport.remove([original, expected], within: roots)
    try FileManager.default.createDirectory(
      at: expected.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? TrialSupport.remove([original, expected], within: roots) }

    try IdentitySample.prepareTrackedCopy(from: TrialSupport.fixtureImage, to: original)
    let before = IdentitySample.capture(original)
    let bookmark = try? IdentitySample.bookmark(for: original)

    var cycleNote: String?
    switch scenario {
    case .rename, .moveSameVolume, .moveCrossVolume:
      try FileManager.default.moveItem(at: original, to: expected)
    case .unmountRemount:
      do {
        cycleNote = try MountControl.cycle(
          for: volumeClass, config: config, allowVirtual: allowVirtual
        ).driveQuitNote
      } catch MountControlError.notApplicable(let reason) {
        return TrialSupport.notApplicable(rep: rep, reason: reason)
      }
    case .unplug:
      break
    }

    let first = TrialSupport.evaluateAll(
      before: before, expected: expected, bookmark: bookmark)
    guard volumeClass == .syncGDrive else {
      return first.mapValues { Verdict(rep: rep, outcome: $0.outcome, reason: $0.reason) }
    }
    Thread.sleep(forTimeInterval: driveSettle)
    let settled = TrialSupport.evaluateAll(
      before: before, expected: expected, bookmark: bookmark)
    var verdicts: [Primitive: Verdict] = [:]
    for (primitive, verdict) in settled {
      // A4 su Drive: il motivo dichiara come è uscito il servizio (`osascript` o `SIGTERM`).
      let reason = [verdict.reason, cycleNote].compactMap { $0 }.joined(separator: "; ")
      verdicts[primitive] = Verdict(
        rep: rep, outcome: verdict.outcome, reason: reason.isEmpty ? nil : reason,
        outcomeImmediate: first[primitive]?.outcome)
    }
    return verdicts
  }

  static func unavailableReason(_ target: CrossVolumeTarget) -> String {
    if case .unavailable(let reason) = target { return reason }
    return CrossVolumeTarget.notConfiguredReason
  }
}

/// Supporto comune alle prove di identità e della matrice.
enum TrialSupport {
  /// `fixtures/IMG_0001.jpg`.
  static var fixtureImage: URL {
    ProbePaths.fixtures.appending(path: Fixtures.imageFileName, directoryHint: .notDirectory)
  }

  /// `fixtures/IMG_0001.xmp`.
  static var fixtureSidecar: URL {
    ProbePaths.fixtures.appending(path: Fixtures.sidecarFileName, directoryHint: .notDirectory)
  }

  /// La configurazione della classe, dopo la guardia.
  static func verifiedConfig(
    _ volumeClass: VolumeClass, config: VolumeConfig, allowVirtual: Bool
  ) throws -> ClassConfig {
    guard let classConfig = config[volumeClass] else {
      throw TrialError.notConfigured(volumeClass)
    }
    let (_, outcome) = VolumeGuard.verify(classConfig, allowVirtual: allowVirtual)
    if case .refused(let reason) = outcome {
      throw TrialError.guardRefused(volumeClass, reason)
    }
    return classConfig
  }

  /// Il verdetto di ogni primitiva sul file atteso, con il bookmark creato prima risolto ora.
  static func evaluateAll(
    before: IdentitySample, expected: URL, bookmark: Data?
  ) -> [Primitive: IdentityVerdict] {
    let after = IdentitySample.capture(expected)
    let resolution = IdentitySample.resolve(bookmark: bookmark)
    var verdicts: [Primitive: IdentityVerdict] = [:]
    for primitive in Primitive.allCases {
      verdicts[primitive] = IdentityVerdict.evaluate(
        primitive: primitive, before: before, after: after, expectedURL: expected,
        resolvedBookmark: resolution)
    }
    return verdicts
  }

  /// Ogni primitiva `non-applicabile` con `reason`.
  static func notApplicable(rep: Int, reason: String) -> [Primitive: Verdict] {
    Dictionary(
      uniqueKeysWithValues: Primitive.allCases.map {
        ($0, Verdict(rep: rep, outcome: .nonApplicabile, reason: reason))
      })
  }

  /// Rimuove gli elementi esistenti di `urls`, solo se stanno strettamente sotto una di `roots`.
  ///
  /// - Throws: `TrialError.outsideRoots` per un percorso fuori dalle radici, prima di rimuovere
  ///   qualunque cosa; l'errore di `removeItem`.
  static func remove(_ urls: [URL], within roots: [URL]) throws {
    let allowed = roots.map { VolumeGuard.canonicalPath($0.fileSystemPath) + "/" }
    let paths = urls.map { VolumeGuard.canonicalPath($0.fileSystemPath) }
    for path in paths where !allowed.contains(where: { path.hasPrefix($0) }) {
      throw TrialError.outsideRoots(path)
    }
    for path in paths {
      var status = stat()
      guard lstat(path, &status) == 0 else { continue }
      try FileManager.default.removeItem(atPath: path)
    }
  }
}
