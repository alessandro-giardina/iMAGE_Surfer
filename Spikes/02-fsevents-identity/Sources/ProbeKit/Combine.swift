import Foundation

/// Errori di `fsbench combine`.
public enum CombineError: Error, Equatable, CustomStringConvertible, LocalizedError {
  /// Nessun parziale da unire.
  case empty
  /// Due parziali hanno lo stesso `kind` e la stessa classe: si nominano entrambi.
  case duplicate(kind: String, volumeClass: String, first: String, second: String)

  public var description: String {
    switch self {
    case .empty: "nessun parziale da unire"
    case .duplicate(let kind, let volumeClass, let first, let second):
      "parziali duplicati \(kind) \(volumeClass): \(first) e \(second)"
    }
  }

  public var errorDescription: String? { description }
}

/// L'unione dei JSON parziali in una sola `Measurement`, con le conclusioni calcolate dalle
/// funzioni pure: `IdentityCombination`, `MatrixRule`, `MechanismRule`.
public enum Combine {
  /// Un parziale con il nome con cui un errore lo indica (di solito il percorso del file).
  public typealias Source = (name: String, partial: PartialRun)

  /// Unisce `partials` in una misura.
  ///
  /// - rifiuta due parziali con lo stesso `kind` e la stessa classe, nominandoli;
  /// - `testOnly` è l'OR dei parziali; host e digest delle fixture sono quelli del primo;
  /// - i `VolumeFacts` sono uno per classe, presi dal primo parziale **della** classe (altrimenti
  ///   dal primo che la nomina), nell'ordine di `VolumeClass.allCases`;
  /// - calcola `adoptedCombination`, poi `matrixLevels`, poi `mechanisms` (una voce per ogni classe
  ///   che ha un parziale);
  /// - se `O6-read-content` (politica predefinita) non risulta trasferito in tutte le ripetizioni
  ///   di una classe con prove sui file non materializzati, aggiunge
  ///   `invalid: ["oracolo cieco: O6 su <classe>"]`.
  ///
  /// - Throws: `CombineError`.
  public static func merge(
    partials: [Source], measurementId: String? = nil, date: Date = Date()
  ) throws -> Measurement {
    guard let first = partials.first?.partial else { throw CombineError.empty }
    var seen: [String: String] = [:]
    for (name, partial) in partials {
      let key = "\(partial.kind)\u{0}\(partial.volumeClass)"
      if let previous = seen[key] {
        throw CombineError.duplicate(
          kind: partial.kind, volumeClass: partial.volumeClass, first: previous, second: name)
      }
      seen[key] = name
    }
    let runs = partials.map(\.partial)

    var measurement = Measurement(
      measurementId: measurementId ?? makeMeasurementId(date: date),
      createdAt: MeasurementWriter.timestamp(date), host: first.host,
      fixturesDigest: first.fixturesDigest, testOnly: runs.contains(where: \.testOnly),
      volumes: mergedVolumes(runs), identity: runs.flatMap(\.identity),
      matrix: runs.flatMap(\.matrix), events: runs.flatMap(\.events),
      dataless: runs.flatMap(\.dataless), datalessSignals: runs.flatMap(\.datalessSignals),
      enumeration: runs.flatMap(\.enumeration))

    measurement.adoptedCombination = IdentityCombination.best(trials: measurement.matrix)
    measurement.matrixLevels = measurement.matrix.map {
      MatrixLevel(
        row: $0.row, trialId: $0.trialId, volumeClass: $0.volumeClass,
        level: MatrixRule.level(trial: $0, combination: measurement.adoptedCombination))
    }
    let classes = orderedClasses(runs.map(\.volumeClass))
    measurement.mechanisms = classes.map { volumeClass in
      let decision = MechanismRule.decide(stats: stats(for: volumeClass, in: measurement))
      return ClassMechanism(
        volumeClass: volumeClass, mechanism: decision.mechanism, limited: decision.limited,
        reasons: decision.reasons)
    }
    measurement.invalid = blindOracles(measurement)
    return measurement
  }

  /// Rilegge i file e li unisce, con il percorso come nome di ciascuno.
  public static func merge(
    files: [URL], measurementId: String? = nil, date: Date = Date()
  ) throws -> Measurement {
    let partials = try files.map {
      (name: $0.fileSystemPath, partial: try MeasurementWriter.load(PartialRun.self, from: $0))
    }
    return try merge(partials: partials, measurementId: measurementId, date: date)
  }

  // MARK: - Statistiche per MechanismRule

  /// Le misure di `volumeClass` lette da `measurement`, con i suoi `matrixLevels` già calcolati.
  public static func stats(for volumeClass: String, in measurement: Measurement) -> MechanismStats {
    let events = measurement.events.filter { $0.volumeClass == volumeClass }
    func tally(_ trialId: String, passed: (EventRep) -> Bool) -> MechanismStats.Tally {
      let trials = events.filter { $0.trialId == trialId }
      let reps = trials.flatMap(\.reps)
      if reps.isEmpty {
        return trials.contains { $0.notApplicableReason != nil } ? .notApplicable : .missing
      }
      return .measured(passed: reps.filter(passed).count, total: reps.count)
    }
    let delivered: (EventRep) -> Bool = { $0.delivered == true }
    let applicable: (EventRep) -> Bool = {
      $0.storeUUIDBefore != nil && $0.storeUUIDBefore == $0.storeUUIDAfter
        && $0.replayed != nil && $0.replayed == $0.expected
    }

    var rowDrops: [MechanismStats.RowDrop] = []
    let levels = measurement.matrixLevels.filter { $0.volumeClass == volumeClass }
    for row in Set(levels.map(\.row)).sorted()
    where MatrixRule.prdLevel(row: row) == MatrixRule.supported {
      if let worst = MatrixRule.worst(levels.filter { $0.row == row }.map(\.level)),
        worst != MatrixRule.supported
      {
        rowDrops.append(MechanismStats.RowDrop(row: row, level: worst))
      }
    }

    let viewOnly = Set(DatalessOp.allCases.filter(\.isViewOnly).map(\.rawValue))
    let transferring = measurement.dataless.filter {
      $0.volumeClass == volumeClass && $0.policy == .default && viewOnly.contains($0.op)
        && $0.reps.contains { $0.transferred == true }
    }.map(\.op)

    return MechanismStats(
      volumeClass: volumeClass,
      e01: tally(EventTrialKind.localWrite.rawValue, passed: delivered),
      e02: tally(EventTrialKind.otherProcess.rawValue, passed: delivered),
      e03: tally(EventTrialKind.otherClient.rawValue, passed: delivered),
      e05: tally(EventTrialKind.persistedId.rawValue, passed: applicable),
      enumerationP95Ms: measurement.enumeration.last { $0.volumeClass == volumeClass }?.p95Ms,
      rowDrops: rowDrops, transferringOps: Array(Set(transferring)).sorted())
  }

  // MARK: - Supporto

  /// Una classe con prove sui file non materializzati il cui `O6-read-content` non è trasferito in
  /// tutte le ripetizioni (o manca) ha un oracolo cieco.
  static func blindOracles(_ measurement: Measurement) -> [String] {
    let classes = orderedClasses(measurement.dataless.map(\.volumeClass))
    return classes.compactMap { volumeClass in
      let reps = measurement.dataless.filter {
        $0.volumeClass == volumeClass && $0.policy == .default
          && $0.op == DatalessOp.readContent.rawValue
      }.flatMap(\.reps)
      let seen = !reps.isEmpty && reps.allSatisfy { $0.transferred == true }
      return seen ? nil : "oracolo cieco: O6 su \(volumeClass)"
    }
  }

  /// Un `VolumeFacts` per classe: dal primo parziale della classe, altrimenti dal primo che la
  /// nomina.
  static func mergedVolumes(_ runs: [PartialRun]) -> [VolumeFacts] {
    var chosen: [String: VolumeFacts] = [:]
    for run in runs {
      if let own = run.volumes.first(where: { $0.volumeClass == run.volumeClass }),
        chosen[run.volumeClass] == nil
      {
        chosen[run.volumeClass] = own
      }
    }
    for facts in runs.flatMap(\.volumes) where chosen[facts.volumeClass] == nil {
      chosen[facts.volumeClass] = facts
    }
    return orderedClasses(Array(chosen.keys)).compactMap { chosen[$0] }
  }

  /// Le classi distinte, nell'ordine di `VolumeClass.allCases`, poi le sconosciute in ordine.
  static func orderedClasses(_ names: [String]) -> [String] {
    let distinct = Set(names)
    let known = VolumeClass.allCases.map(\.rawValue).filter { distinct.contains($0) }
    return known + distinct.subtracting(known).sorted()
  }
}

extension Combine {
  /// Il segnaposto che sostituisce l'account nei percorsi di Google Drive.
  public static let accountPlaceholder = "GoogleDrive-<account>"

  /// La misura serializzata senza l'account di Google Drive: ogni `GoogleDrive-<account>` dei
  /// percorsi sotto `~/Library/CloudStorage` (che contiene l'indirizzo dell'account) diventa
  /// `GoogleDrive-<account>`. La misura si versiona, e l'account non deve finire nel repository,
  /// come `.data/volumes.json`.
  public static func redactingAccounts(_ data: Data) -> Data {
    guard let text = String(data: data, encoding: .utf8) else { return data }
    let redacted = text.replacingOccurrences(
      of: #"GoogleDrive-[^/"\\]+"#, with: accountPlaceholder, options: .regularExpression)
    return Data(redacted.utf8)
  }
}
