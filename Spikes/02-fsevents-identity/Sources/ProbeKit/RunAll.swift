import Foundation

/// `fsbench run-all`: tutte le prove automatiche sulle classi configurate, in sequenza. Le prove
/// manuali (`remote-change`, `unplug-cycle`, `erase-history`) e il `dataless prepare` di Drive
/// restano sottocomandi separati.
public enum RunAll {
  /// L'ordine in cui si scorrono le classi.
  public static let order: [VolumeClass] = [
    .apfsLocal, .externalAPFS, .externalExFAT, .networkSMB, .syncGDrive,
  ]

  /// Un passo di `run-all` su una classe: il `kind` del parziale che scrive.
  public enum Step: String, Sendable, Equatable, CaseIterable {
    case identity
    case matrix
    case events
    case enumeration
    case datalessPrepare = "dataless-prepare"
    case dataless

    /// I passi per la classe: `identity`, `matrix`, `events`, `enumeration`; per SMB anche
    /// `dataless prepare` e `dataless run`; per Drive solo `dataless run`, che richiede un
    /// `prepare` già fatto.
    public static func steps(for volumeClass: VolumeClass) -> [Step] {
      let base: [Step] = [.identity, .matrix, .events, .enumeration]
      switch volumeClass {
      case .networkSMB: return base + [.datalessPrepare, .dataless]
      case .syncGDrive: return base + [.dataless]
      case .apfsLocal, .externalAPFS, .externalExFAT: return base
      }
    }
  }

  /// Un `PartialRun` vuoto di tipo `kind` per la classe, dopo la guardia: i `VolumeFacts` della
  /// classe e, con `includeTarget`, della destinazione «tra volumi»; `testOnly` se una delle due
  /// guardie accetta solo per l'eccezione dei test.
  ///
  /// - Throws: `TrialError` se la classe non è configurata o la guardia rifiuta; l'errore della
  ///   lettura del manifest delle fixture.
  public static func makePartial(
    kind: String, volumeClass: VolumeClass, config: VolumeConfig, includeTarget: Bool,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment
  ) throws -> PartialRun {
    guard let classConfig = config[volumeClass] else {
      throw TrialError.notConfigured(volumeClass)
    }
    let (inspection, outcome) = VolumeGuard.verify(classConfig, allowVirtual: allowVirtual)
    if case .refused(let reason) = outcome { throw TrialError.guardRefused(volumeClass, reason) }
    let target: CrossVolumeTarget =
      includeTarget
      ? CrossVolumeTarget.resolve(for: volumeClass, config: config, allowVirtual: allowVirtual)
      : .unavailable("non usata")
    return PartialRun(
      kind: kind, volumeClass: volumeClass.rawValue,
      startedAt: MeasurementWriter.timestamp(Date()), host: HostFingerprint.current(),
      fixturesDigest: try Fixtures.manifestDigest(),
      testOnly: outcome.testOnly || target.testOnly,
      volumes: [inspection.facts] + (target.facts.map { [$0] } ?? []))
  }

  /// Esegue un passo e scrive il suo parziale; `prepare` non scrive un parziale.
  ///
  /// - Returns: il parziale scritto, oppure `nil` per `dataless-prepare`.
  @discardableResult
  public static func perform(
    _ step: Step, volumeClass: VolumeClass, config: VolumeConfig, repetitions: Int,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment,
    executable: String = ExternalOp.currentExecutable,
    waitForEnter: () -> Void = { _ = readLine() },
    print: (String) -> Void
  ) throws -> URL? {
    if step == .datalessPrepare {
      try DatalessTrials.prepare(
        volumeClass: volumeClass, config: config, allowVirtual: allowVirtual,
        waitForEnter: waitForEnter, print: print)
      return nil
    }
    var partial = try makePartial(
      kind: step.rawValue, volumeClass: volumeClass, config: config,
      includeTarget: step == .identity || step == .matrix, allowVirtual: allowVirtual)
    switch step {
    case .identity:
      partial.identity = try IdentityTrials.run(
        volumeClass: volumeClass, config: config, repetitions: repetitions,
        allowVirtual: allowVirtual, print: print)
    case .matrix:
      partial.matrix = try MatrixTrials.run(
        volumeClass: volumeClass, config: config, repetitions: repetitions,
        allowVirtual: allowVirtual, executable: executable, print: print)
    case .events:
      partial.events = try EventTrials.run(
        volumeClass: volumeClass, config: config, repetitions: repetitions,
        allowVirtual: allowVirtual, executable: executable, print: print)
    case .enumeration:
      partial.enumeration = [
        try EnumerationCost.run(
          volumeClass: volumeClass, config: config, repetitions: repetitions,
          allowVirtual: allowVirtual, print: print)
      ]
    case .dataless:
      let result = try DatalessTrials.run(
        volumeClass: volumeClass, config: config, allowVirtual: allowVirtual, print: print)
      partial.dataless = result.trials
      partial.datalessSignals = result.signals
    case .datalessPrepare:
      return nil
    }
    let written = try MeasurementWriter.writePartial(partial)
    print("MISURA-PARZIALE \(written.fileSystemPath)")
    return written
  }

  /// Scorre le classi in `order`. Una classe non configurata stampa
  /// `SALTATA <classe> non configurata`. Per una classe configurata verifica la guardia, esegue i
  /// passi di `Step.steps(for:)` (un passo che fallisce stampa `ERRORE <classe> <passo>: <motivo>`
  /// e non ferma i successivi) e stampa `RIEPILOGO <classe> prove=<n> parziali=<percorsi>`, con
  /// `n` il numero di righe `PROVA` e i percorsi separati da virgole (`-` se nessuno).
  ///
  /// - Returns: falso se una classe configurata ha fallito (guardia o passo).
  public static func run(
    config: VolumeConfig, repetitions: Int,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment,
    executable: String = ExternalOp.currentExecutable,
    waitForEnter: () -> Void = { _ = readLine() },
    print: (String) -> Void
  ) -> Bool {
    var allOK = true
    for volumeClass in order {
      let name = volumeClass.rawValue
      guard let classConfig = config[volumeClass] else {
        print("SALTATA \(name) non configurata")
        continue
      }
      var trials = 0
      var written: [String] = []
      let counting: (String) -> Void = { line in
        if line.hasPrefix("PROVA ") { trials += 1 }
        print(line)
      }
      let (_, outcome) = VolumeGuard.verify(classConfig, allowVirtual: allowVirtual)
      if case .refused(let reason) = outcome {
        print("ERRORE \(name) guardia: \(reason)")
        allOK = false
      } else {
        for step in Step.steps(for: volumeClass) {
          do {
            if let url = try perform(
              step, volumeClass: volumeClass, config: config, repetitions: repetitions,
              allowVirtual: allowVirtual, executable: executable, waitForEnter: waitForEnter,
              print: counting)
            {
              written.append(url.fileSystemPath)
            }
          } catch {
            print("ERRORE \(name) \(step.rawValue): \(error.localizedDescription)")
            allOK = false
          }
        }
      }
      print(
        "RIEPILOGO \(name) prove=\(trials) parziali="
          + (written.isEmpty ? "-" : written.joined(separator: ",")))
    }
    return allOK
  }
}
