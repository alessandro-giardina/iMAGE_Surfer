import Foundation
import Testing

@testable import ProbeKit

/// Oracolo eseguibile del documento del cancello n°2: ogni cella di `RESULT.md` deve trovare la sua
/// prova nel JSON versionato sotto `measurements/`, e ogni elemento rilevante del JSON deve avere la
/// sua riga.
///
/// Ogni controllo è una funzione pura del testo del documento e della misura, che restituisce i
/// rilievi trovati: i test la applicano a `RESULT.md`, i test di controllo a copie alterate in
/// memoria, per dimostrare che il confronto può fallire. Le attese vengono dal JSON decodificato
/// come `Measurement` e dal ricalcolo con le funzioni pure (`IdentityCombination.best`,
/// `MatrixRule.level`, `MechanismRule.decide`), mai dal documento stesso. Nessun conteggio ha
/// tolleranza; un rilievo si corregge in `RESULT.md`, mai nel JSON.
@Suite("Tracciabilità di RESULT.md sulla misura versionata")
struct ResultTraceabilityTests {
  static let resultURL = ProbePaths.packageRoot.appending(
    path: "RESULT.md", directoryHint: .notDirectory)
  /// I documenti pubblicati accanto alla misura, che non devono contenere un indirizzo e-mail.
  static let publishedDocuments = ["RESULT.md", "SINTESI.md", "PROCEDURE.md"]

  // Titoli delle sezioni di `RESULT.md` e inizio dell'intestazione delle loro tabelle.
  static let configurationSection = "Configurazione"
  static let configurationHeader = "| Classe | Realizzazione |"
  static let primitivesSection = "Primitive per classe di volume"
  static let primitivesHeader = "| Primitiva |"
  static let eventsSection = "Smontaggio, rimontaggio e cronologia"
  static let eventsHeader = "| Classe | A smontaggio |"
  static let mechanismSection = "Meccanismo di aggiornamento per classe"
  static let mechanismHeader = "| Classe | Consegna dal banco |"
  static let limitedSubsection = "Classi a supporto limitato"
  static let datalessSection = "File non materializzati"
  static let datalessHeader = "| Classe | Operazione |"
  static let signalsHeader = "| Classe | Segnale |"
  static let matrixSection = "Matrice dei casi di FR-054"
  static let matrixHeader = "| Caso | Livello PRD |"
  static let combinationPrefix = "Combinazione adottata:"
  static let unsupportedSection = "Primitive e classi non supportate"
  static let unsupportedHeader = "| Elemento | Classe |"
  static let adrSections = ["Esito su ADR-011", "Esito su ADR-012"]
  static let replacementSubsection = "Testo di sostituzione"

  /// Le classi delle colonne di § *Primitive* e § *Matrice*, nell'ordine del documento.
  static let columnClasses = VolumeClass.allCases

  /// Il nome di ogni primitiva nella prima colonna di § *Primitive* e § *Non supportate*.
  static let primitiveNames: [Primitive: String] = [
    .resourceId: "identificatore di risorsa", .fileId: "identificatore di file",
    .documentId: "identificatore di documento", .volumeUuid: "identificatore di volume",
    .bookmark: "bookmark persistente",
  ]

  /// L'abbreviazione di ogni scenario nelle celle di § *Primitive*.
  static let scenarioNames: [Scenario: String] = [
    .rename: "rin", .moveSameVolume: "stesso", .moveCrossVolume: "tra", .unmountRemount: "smo",
    .unplug: "estr",
  ]

  /// Le 10 righe di FR-054 nel testo e nell'ordine di `docs/PRD.md`, con il livello del PRD.
  static let prdCases: [(text: String, level: String)] = [
    ("Rinomina o spostamento eseguiti dall'app", "supportato"),
    ("Rinomina nella cartella osservata, con sidecar presente accanto", "supportato"),
    ("Immagine e sidecar spostati insieme in un'altra cartella poi aperta nell'app", "supportato"),
    ("Salvataggio atomico dell'immagine da un'altra applicazione, sidecar intatto", "supportato"),
    ("Copia dell'immagine con il suo sidecar", "supportato"),
    ("Immagine spostata da sola, sidecar lasciato indietro", "non supportato"),
    ("Immagine spostata su un altro volume senza sidecar", "non supportato"),
    ("Immagine con contenuto modificato e sidecar assente", "non supportato"),
    ("Immagine ritrovata in una cartella già indicizzata, senza sidecar", "recupero best-effort"),
    ("Sidecar orfano, immagine corrispondente non trovata", "recupero best-effort, segnalato"),
  ]

  /// Le operazioni di sola visualizzazione (O1–O5) del piano, per il ricalcolo del meccanismo.
  static let viewOnlyOps: Set<String> = [
    "O1-enumerate", "O2-stat", "O3-type", "O4-bookmark", "O5-image-metadata",
  ]
  static let readContentOp = "O6-read-content"
  static let e01 = "E01-local-write"
  static let e02 = "E02-other-process"
  static let e03 = "E03-other-client"
  static let e04 = "E04-unmount-remount"
  static let e05 = "E05-persisted-id"
  static let e06Prefix = "E06-"

  let document: String
  let measurementFile: URL
  let measurement: ProbeKit.Measurement

  init() throws {
    document = try String(contentsOf: Self.resultURL, encoding: .utf8)
    let files = try FileManager.default.contentsOfDirectory(
      at: ProbePaths.measurements, includingPropertiesForKeys: nil
    )
    .filter { !$0.lastPathComponent.hasPrefix(".") }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }
    try #require(
      files.count == 1,
      "measurements/ deve contenere un solo file: \(files.map(\.lastPathComponent))")
    try #require(files[0].pathExtension == "json", "measurements/ non contiene un JSON")
    measurementFile = files[0]
    measurement = try MeasurementWriter.load(ProbeKit.Measurement.self, from: measurementFile)
  }

  // MARK: - Lettura del documento

  /// Il testo della sezione `## <title>`, fino alla sezione successiva dello stesso livello; `nil`
  /// se manca. Copiato da Spikes/04-crash-recovery e adattato.
  static func section(_ title: String, in document: String) -> String? {
    let lines = document.components(separatedBy: "\n")
    guard let start = lines.firstIndex(where: { $0 == "## \(title)" }) else { return nil }
    let end = lines[(start + 1)...].firstIndex { $0.hasPrefix("## ") } ?? lines.count
    return lines[start..<end].joined(separator: "\n")
  }

  /// Il testo di una sottosezione `### <title>` di `text`, fino al titolo successivo di qualunque
  /// livello; `nil` se manca. Copiato da Spikes/04-crash-recovery.
  static func subsection(_ title: String, in text: String) -> String? {
    let lines = text.components(separatedBy: "\n")
    guard let start = lines.firstIndex(where: { $0 == "### \(title)" }) else { return nil }
    let end = lines[(start + 1)...].firstIndex { $0.hasPrefix("#") } ?? lines.count
    return lines[(start + 1)..<end].joined(separator: "\n")
  }

  /// L'intestazione e le righe della tabella che segue la riga che comincia con `header`, come
  /// celle senza spazi ai bordi; `nil` se l'intestazione manca. La tabella finisce alla prima riga
  /// che non comincia con `|`. Copiato da Spikes/04-crash-recovery e adattato: restituisce anche le
  /// celle dell'intestazione.
  static func tableRows(in text: String, header: String) -> (header: [String], rows: [[String]])? {
    var rows: [[String]] = []
    var headerCells: [String]?
    var inTable = false
    for line in text.components(separatedBy: "\n") {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if headerCells == nil, trimmed.hasPrefix(header) {
        headerCells = cells(of: trimmed)
        inTable = true
        continue
      }
      guard inTable else { continue }
      guard trimmed.hasPrefix("|") else {
        inTable = false
        continue
      }
      if trimmed.hasPrefix("|---") { continue }
      rows.append(cells(of: trimmed))
    }
    return headerCells.map { ($0, rows) }
  }

  /// Le celle di una riga di tabella.
  static func cells(of line: String) -> [String] {
    line.trimmingCharacters(in: .whitespaces)
      .split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast()
      .map { $0.trimmingCharacters(in: .whitespaces) }
  }

  /// Le righe ben formate della tabella di una sezione. Una sezione o una tabella assente, o una
  /// riga con un numero di colonne diverso da quello dell'intestazione, è un rilievo; le righe
  /// malformate sono escluse dai confronti successivi.
  static func table(
    _ title: String, header: String, in document: String, findings: inout [String]
  ) -> (header: [String], rows: [[String]]) {
    guard let text = section(title, in: document) else {
      findings.append("§ \(title): sezione assente")
      return ([], [])
    }
    guard let parsed = tableRows(in: text, header: header) else {
      findings.append("§ \(title): tabella «\(header)» assente")
      return ([], [])
    }
    var wellFormed: [[String]] = []
    for row in parsed.rows {
      if row.count == parsed.header.count {
        wellFormed.append(row)
      } else {
        findings.append(
          "§ \(title): riga «\(row.first ?? "")» con \(row.count) colonne invece di "
            + "\(parsed.header.count)")
      }
    }
    return (parsed.header, wellFormed)
  }

  /// Il testo fra apici inversi, se `text` è tutto fra apici inversi; altrimenti `text`.
  static func unquoted(_ text: String) -> String {
    guard text.count >= 2, text.hasPrefix("`"), text.hasSuffix("`") else { return text }
    return String(text.dropFirst().dropLast())
  }

  /// I testi fra apici inversi di `text`, nell'ordine.
  static func quotedTokens(_ text: String) -> [String] {
    text.matches(of: /`([^`]+)`/).map { String($0.1) }
  }

  /// `sì`, `no`, oppure `n/d` per un valore assente.
  static func yesNo(_ value: Bool?) -> String {
    value.map { $0 ? "sì" : "no" } ?? "n/d"
  }

  /// Un decimale con il punto, arrotondato come nel documento: `21.7`.
  static func decimal(_ value: Double) -> String {
    String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
  }

  /// Corrispondenza biunivoca fra le chiavi delle righe e le chiavi attese.
  static func bijection(_ rowKeys: [String], _ expectedKeys: [String], context: String)
    -> [String]
  {
    var findings: [String] = []
    for key in expectedKeys where !rowKeys.contains(key) {
      findings.append("\(context): manca la riga di \(key)")
    }
    for key in rowKeys where !expectedKeys.contains(key) {
      findings.append("\(context): riga senza corrispondenza nel JSON: \(key)")
    }
    let repeated = Dictionary(grouping: rowKeys, by: { $0 }).filter { $0.value.count > 1 }.keys
    for key in repeated.sorted() {
      findings.append("\(context): riga ripetuta: \(key)")
    }
    return findings
  }

  /// I flag `<Nome> k/n` scritti in `text`, come conteggio per flag, e i totali dichiarati; `nil`
  /// se un flag compare due volte.
  static func flagCounts(_ text: String) -> (counts: [String: Int], totals: [Int])? {
    var counts: [String: Int] = [:]
    var totals: [Int] = []
    for match in text.matches(of: /([A-Z][A-Za-z]+) (\d+)\/(\d+)/) {
      let name = String(match.1)
      guard counts[name] == nil, let count = Int(match.2), let total = Int(match.3) else {
        return nil
      }
      counts[name] = count
      totals.append(total)
    }
    return (counts, totals)
  }

  /// Per ogni flag, il numero di elementi di `flagSets` che lo contengono.
  static func expectedFlagCounts(_ flagSets: [[String]]) -> [String: Int] {
    var counts: [String: Int] = [:]
    for flags in flagSets {
      for flag in Set(flags) { counts[flag, default: 0] += 1 }
    }
    return counts
  }

  static func render(_ counts: [String: Int]) -> String {
    counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
  }

  /// Rilievi se `text` non dichiara esattamente i flag `expected`, ciascuno su `total`.
  static func compareFlags(
    _ text: String, expected: [String: Int], total: Int, context: String
  ) -> [String] {
    guard let parsed = flagCounts(text) else {
      return ["\(context): «\(text)» ripete un flag"]
    }
    var findings: [String] = []
    if parsed.counts != expected {
      findings.append(
        "\(context): scritto «\(render(parsed.counts))», JSON «\(render(expected))»")
    }
    for written in parsed.totals where written != total {
      findings.append("\(context): totale scritto \(written), JSON \(total)")
    }
    return findings
  }

  // MARK: - Ricalcolo dai dati grezzi

  /// I livelli di ogni prova della matrice ricalcolati con `IdentityCombination.best` e
  /// `MatrixRule.level` sui dati grezzi, senza leggere i campi calcolati da `combine`.
  static func recomputedLevels(_ measurement: ProbeKit.Measurement) -> [MatrixLevel] {
    let combination = IdentityCombination.best(trials: measurement.matrix)
    return measurement.matrix.map {
      MatrixLevel(
        row: $0.row, trialId: $0.trialId, volumeClass: $0.volumeClass,
        level: MatrixRule.level(trial: $0, combination: combination))
    }
  }

  /// L'esito aggregato di una prova sugli eventi su una classe, ricalcolato dalle ripetizioni.
  static func tally(
    _ trialId: String, _ volumeClass: String, in measurement: ProbeKit.Measurement,
    passed: (EventRep) -> Bool
  ) -> MechanismStats.Tally {
    let trials = measurement.events.filter {
      $0.volumeClass == volumeClass && $0.trialId == trialId
    }
    let reps = trials.flatMap(\.reps)
    if reps.isEmpty {
      return trials.contains { $0.notApplicableReason != nil } ? .notApplicable : .missing
    }
    return .measured(passed: reps.filter(passed).count, total: reps.count)
  }

  /// L'id persistito è applicabile se l'UUID dell'archivio esiste e non cambia, e le modifiche
  /// attese sono riprodotte prima di `HistoryDone`.
  static func isApplicable(_ rep: EventRep) -> Bool {
    rep.storeUUIDBefore != nil && rep.storeUUIDBefore == rep.storeUUIDAfter
      && rep.replayed != nil && rep.replayed == rep.expected
  }

  /// Le misure di `volumeClass` per `MechanismRule.decide`, ricalcolate dal test e non prese da
  /// `Combine.stats`: un `combine` difettoso non si nasconde dietro sé stesso.
  static func recomputedStats(_ volumeClass: String, in measurement: ProbeKit.Measurement)
    -> MechanismStats
  {
    let delivered: (EventRep) -> Bool = { $0.delivered == true }
    let levels = recomputedLevels(measurement).filter { $0.volumeClass == volumeClass }
    var drops: [MechanismStats.RowDrop] = []
    for row in Set(levels.map(\.row)).sorted() where MatrixRule.prdLevel(row: row) == "supportato" {
      let rowLevels = levels.filter { $0.row == row }.map(\.level)
      if let worst = MatrixRule.worst(rowLevels), worst != MatrixRule.supported {
        drops.append(MechanismStats.RowDrop(row: row, level: worst))
      }
    }
    let transferring = Set(
      measurement.dataless.filter {
        $0.volumeClass == volumeClass && $0.policy == .default && viewOnlyOps.contains($0.op)
          && $0.reps.contains { $0.transferred == true }
      }.map(\.op))
    let samples = measurement.enumeration.last { $0.volumeClass == volumeClass }?.samplesMs
    return MechanismStats(
      volumeClass: volumeClass,
      e01: tally(e01, volumeClass, in: measurement, passed: delivered),
      e02: tally(e02, volumeClass, in: measurement, passed: delivered),
      e03: tally(e03, volumeClass, in: measurement, passed: delivered),
      e05: tally(e05, volumeClass, in: measurement, passed: isApplicable),
      enumerationP95Ms: samples.flatMap { percentile($0, 95) },
      rowDrops: drops, transferringOps: transferring.sorted())
  }

  /// `k/n` di un esito aggregato, `n/a` se non applicabile.
  static func render(_ tally: MechanismStats.Tally) -> String {
    switch tally {
    case .measured(let passed, let total): "\(passed)/\(total)"
    case .notApplicable: "n/a"
    case .missing: "non misurato"
    }
  }

  /// Il livello della regola corrispondente al testo del livello nel PRD.
  static func ruleLevel(prdText: String) -> String? {
    switch prdText {
    case "supportato": MatrixRule.supported
    case "non supportato": MatrixRule.unsupported
    case "recupero best-effort", "recupero best-effort, segnalato": MatrixRule.bestEffort
    default: nil
    }
  }

  // MARK: - Controlli, uno per passo del contratto

  /// Passo 2: la misura versionata è valida, non di prova, e i volumi esterni sono fisici.
  static func validityFindings(_ measurement: ProbeKit.Measurement) -> [String] {
    var findings: [String] = []
    if measurement.testOnly { findings.append("misura: testOnly è vero") }
    if !measurement.invalid.isEmpty {
      findings.append("misura: invalid non vuoto: \(measurement.invalid)")
    }
    for volumeClass in VolumeClass.allCases where volumeClass.isExternal {
      let name = volumeClass.rawValue
      guard let facts = measurement.volumes.first(where: { $0.volumeClass == name }) else {
        findings.append("misura: mancano i fatti del volume \(name)")
        continue
      }
      if facts.isInternal != false {
        findings.append("misura: \(name) ha il disco fisico interno (\(yesNo(facts.isInternal)))")
      }
      if facts.busProtocol == nil || facts.busProtocol == "Disk Image" {
        findings.append("misura: \(name) ha BusProtocol «\(facts.busProtocol ?? "nil")»")
      }
      if facts.virtualOrPhysical == nil || facts.virtualOrPhysical == "Virtual" {
        findings.append(
          "misura: \(name) ha VirtualOrPhysical «\(facts.virtualOrPhysical ?? "nil")»")
      }
    }
    return findings
  }

  /// Passo 2 e 3: `measurementId` e § *Configurazione*.
  static func configurationFindings(
    _ document: String, _ measurement: ProbeKit.Measurement, fileName: String
  ) -> [String] {
    var findings: [String] = []
    let title = configurationSection
    if fileName != "\(measurement.measurementId).json" {
      findings.append("misura: il file \(fileName) non porta il measurementId")
    }
    if !isValidMeasurementId(measurement.measurementId) {
      findings.append("misura: measurementId malformato \(measurement.measurementId)")
    }
    guard let text = section(title, in: document) else {
      return findings + ["§ \(title): sezione assente"]
    }
    if !text.contains("`\(measurement.measurementId)`") {
      findings.append("§ \(title): non cita il measurementId \(measurement.measurementId)")
    }
    let lines = text.components(separatedBy: "\n")
    if let line = lines.first(where: { $0.hasPrefix("- Protocollo di rete:") }) {
      let version = measurement.volumes.first { $0.volumeClass == "network-smb" }?.smbVersion
      if !line.contains("SMB") || version.map({ !line.contains($0) }) ?? true {
        findings.append("§ \(title): il protocollo non nomina SMB \(version ?? "nil")")
      }
    } else {
      findings.append("§ \(title): manca la riga del protocollo di rete")
    }
    if let line = lines.first(where: { $0.hasPrefix("- Servizio di sincronizzazione:") }) {
      if !line.contains("Google Drive per desktop") {
        findings.append("§ \(title): il servizio non è Google Drive per desktop")
      }
    } else {
      findings.append("§ \(title): manca la riga del servizio di sincronizzazione")
    }

    let rows = table(title, header: configurationHeader, in: document, findings: &findings).rows
    let keys = rows.map { unquoted($0[0]) }
    findings += bijection(
      keys, measurement.volumes.map(\.volumeClass), context: "§ \(title)")
    for row in rows {
      let name = unquoted(row[0])
      guard let facts = measurement.volumes.first(where: { $0.volumeClass == name }) else {
        continue
      }
      let physical =
        facts.busProtocol == nil && facts.virtualOrPhysical == nil
        ? "n/d" : "\(facts.busProtocol ?? "n/d"), \(facts.virtualOrPhysical ?? "n/d")"
      let expected = [
        ("Formato", facts.format ?? "n/d", row[2]),
        ("Locale", yesNo(facts.isLocal), row[3]),
        ("Interno", yesNo(facts.isInternal), row[4]),
        ("Fisico", physical, row[5]),
        ("Archivio FSEvents", facts.fsEventsStoreUUID ?? "assente", row[6]),
        ("ID persistenti", yesNo(facts.supportsPersistentIDs), row[7]),
      ]
      for (column, value, written) in expected where written != value {
        findings.append("§ \(title) \(name) «\(column)»: scritto «\(written)», JSON «\(value)»")
      }
      var mentions = [facts.mediaName, facts.physicalDisk].compactMap { $0 }
      if let volumeName = VolumeClass(rawValue: name)?.expectedVolumeName {
        mentions.append(volumeName)
      }
      for mention in mentions where !row[1].contains(mention) {
        findings.append("§ \(title) \(name) «Realizzazione»: non nomina \(mention)")
      }
    }
    return findings
  }

  /// Passo 4: § *Primitive per classe di volume*, in entrambe le direzioni.
  static func primitivesFindings(_ document: String, _ measurement: ProbeKit.Measurement)
    -> [String]
  {
    var findings: [String] = []
    let title = primitivesSection
    let parsed = table(title, header: primitivesHeader, in: document, findings: &findings)
    let expectedHeader = ["Primitiva"] + columnClasses.map(\.columnTitle)
    if !parsed.header.isEmpty, parsed.header != expectedHeader {
      findings.append("§ \(title): intestazione \(parsed.header), attesa \(expectedHeader)")
    }
    let primitiveByName = Dictionary(uniqueKeysWithValues: primitiveNames.map { ($1, $0) })
    let scenarioByName = Dictionary(uniqueKeysWithValues: scenarioNames.map { ($1, $0) })
    findings += bijection(
      parsed.rows.map(\.[0]), Primitive.allCases.compactMap { primitiveNames[$0] },
      context: "§ \(title)")

    var written: [String: String] = [:]
    for row in parsed.rows where parsed.header.count == expectedHeader.count {
      guard let primitive = primitiveByName[row[0]] else { continue }
      for (index, volumeClass) in columnClasses.enumerated() {
        for fragment in row[index + 1].components(separatedBy: " · ") {
          let parts = fragment.split(separator: " ", maxSplits: 1).map(String.init)
          guard parts.count == 2, let scenario = scenarioByName[parts[0]] else {
            findings.append(
              "§ \(title) \(row[0]) \(volumeClass.rawValue): «\(fragment)» malformato")
            continue
          }
          let key = "\(volumeClass.rawValue)/\(primitive.rawValue)/\(scenario.rawValue)"
          if written[key] != nil { findings.append("§ \(title): frammento ripetuto \(key)") }
          written[key] = parts[1]
        }
      }
    }

    var expectedKeys: [String] = []
    for cell in measurement.identity {
      let key = "\(cell.volumeClass)/\(cell.primitive.rawValue)/\(cell.scenario.rawValue)"
      expectedKeys.append(key)
      guard let value = written[key] else {
        findings.append("§ \(title): manca il frammento di \(key)")
        continue
      }
      let outcomes = cell.verdicts.map(\.outcome)
      let expected: String
      if !outcomes.isEmpty, outcomes.allSatisfy({ $0 == .nonDisponibile }) {
        expected = "n/d"
      } else if !outcomes.isEmpty, outcomes.allSatisfy({ $0 == .nonApplicabile }) {
        expected = "n/a"
      } else {
        expected = "\(outcomes.filter { $0 == .sopravvive }.count)/\(outcomes.count)"
      }
      if value != expected {
        findings.append("§ \(title) \(key): scritto «\(value)», JSON «\(expected)»")
      }
    }
    for key in written.keys.sorted() where !expectedKeys.contains(key) {
      findings.append("§ \(title): frammento senza cella nel JSON: \(key)")
    }
    return findings
  }

  /// Passo 5: § *Smontaggio, rimontaggio e cronologia*.
  static func eventsFindings(_ document: String, _ measurement: ProbeKit.Measurement) -> [String] {
    var findings: [String] = []
    let title = eventsSection
    let rows = table(title, header: eventsHeader, in: document, findings: &findings).rows
    let classes = measurement.volumes.map(\.volumeClass)
    findings += bijection(rows.map { unquoted($0[0]) }, classes, context: "§ \(title)")
    for row in rows where row.count == 7 {
      let name = unquoted(row[0])
      guard classes.contains(name) else { continue }
      let context = "§ \(title) \(name)"
      let unmount = measurement.events.filter { $0.volumeClass == name && $0.trialId == e04 }
      let automatic = unmount.filter { !$0.manual }.flatMap(\.reps)
      let manual = unmount.filter(\.manual).flatMap(\.reps)

      if automatic.isEmpty && manual.isEmpty {
        if !unmount.contains(where: { $0.notApplicableReason != nil }) {
          findings.append("\(context): E04 assente dal JSON")
        }
        for (column, cell) in [(1, row[1]), (2, row[2]), (3, row[3])] where !cell.hasPrefix("n/a") {
          findings.append("\(context) colonna \(column): «\(cell)», ma E04 non è applicabile")
        }
      } else {
        for (cell, phases, label) in [
          (row[1], (EventRep.Phase.rootUnmount, EventRep.Phase.parentUnmount), "a smontaggio"),
          (row[2], (EventRep.Phase.rootRemount, EventRep.Phase.parentRemount), "a rimontaggio"),
        ] {
          findings += phaseFindings(
            cell, automatic: automatic, manual: manual, root: phases.0, parent: phases.1,
            context: "\(context) \(label)")
        }
        findings += streamFindings(
          row[3], automatic: automatic, manual: manual, context: "\(context) flusso")
      }
      findings += persistedFindings(
        row[4],
        reps: measurement.events.filter { $0.volumeClass == name && $0.trialId == e05 }
          .flatMap(\.reps), context: "\(context) id persistito")
      findings += provocationFindings(
        row[5],
        trials: measurement.events.filter {
          $0.volumeClass == name && $0.trialId.hasPrefix(e06Prefix)
        }, context: "\(context) provocazione")
    }
    return findings
  }

  /// I flag di una fase (smontaggio o rimontaggio): la parte automatica e, se ci sono, le
  /// ripetizioni manuali di estrazione dopo ` · estrazione`.
  static func phaseFindings(
    _ cell: String, automatic: [EventRep], manual: [EventRep], root: EventRep.Phase,
    parent: EventRep.Phase, context: String
  ) -> [String] {
    var findings: [String] = []
    let parts = cell.components(separatedBy: " · ")
    let manualParts = parts.filter { $0.hasPrefix("estrazione") }
    let automaticParts = parts.filter { !$0.hasPrefix("estrazione") }
    for (reps, written, label) in [
      (automatic, automaticParts, "automatico"), (manual, manualParts, "estrazione"),
    ] {
      if reps.isEmpty {
        if !written.isEmpty { findings.append("\(context): parte \(label) senza ripetizioni") }
        continue
      }
      guard written.count == 1 else {
        findings.append("\(context): \(written.count) parti \(label) invece di 1")
        continue
      }
      findings += phasePartFindings(
        written[0], reps: reps, root: root, parent: parent, context: "\(context) \(label)")
    }
    return findings
  }

  /// Una parte di una fase: `radice: …; genitore: …`, più le negazioni `nessun <Flag> (0/n)`.
  static func phasePartFindings(
    _ part: String, reps: [EventRep], root: EventRep.Phase, parent: EventRep.Phase,
    context: String
  ) -> [String] {
    var findings: [String] = []
    if reps.contains(where: { $0.phaseFlags == nil }) {
      findings.append("\(context): ripetizioni senza phaseFlags nel JSON")
    }
    func flags(_ phase: EventRep.Phase) -> [[String]] {
      reps.map { $0.phaseFlags?[phase.rawValue] ?? [] }
    }
    let segments = part.components(separatedBy: "; ")
    for (stream, phase) in [("radice", root), ("genitore", parent)] {
      let matching = segments.filter { $0.contains(stream) }
      guard matching.count == 1 else {
        findings.append("\(context): \(matching.count) segmenti «\(stream)» invece di 1")
        continue
      }
      let segment = matching[0]
      let expected = expectedFlagCounts(flags(phase))
      if let none = segment.firstMatch(of: /nessun flag \((\d+)\/(\d+)\)/) {
        let total = "\(reps.count)/\(reps.count)"
        if !expected.isEmpty || "\(none.1)/\(none.2)" != total {
          findings.append(
            "\(context) \(stream): «nessun flag (\(none.1)/\(none.2))», JSON «\(render(expected))» "
              + "su \(reps.count)")
        }
      } else {
        findings += compareFlags(
          segment, expected: expected, total: reps.count, context: "\(context) \(stream)")
      }
    }
    let both = zip(flags(root), flags(parent)).map { $0 + $1 }
    let counts = expectedFlagCounts(both)
    for segment in segments where !segment.contains("radice") && !segment.contains("genitore") {
      guard let none = segment.wholeMatch(of: /nessun ([A-Za-z]+) \((\d+)\/(\d+)\)/) else {
        findings.append("\(context): segmento non riconosciuto «\(segment)»")
        continue
      }
      let flag = String(none.1)
      if counts[flag, default: 0] != 0 || Int(none.2) != 0 || Int(none.3) != reps.count {
        findings.append(
          "\(context): «\(segment)», JSON \(flag) in \(counts[flag, default: 0]) su \(reps.count)")
      }
    }
    return findings
  }

  /// «Flusso dopo il rimontaggio»: `sì k/n` per la parte automatica e per l'estrazione.
  static func streamFindings(
    _ cell: String, automatic: [EventRep], manual: [EventRep], context: String
  ) -> [String] {
    var findings: [String] = []
    let parts = cell.components(separatedBy: " · ")
    let manualParts = parts.filter { $0.hasPrefix("estrazione") }
    let automaticParts = parts.filter { !$0.hasPrefix("estrazione") }
    for (reps, written, label) in [
      (automatic, automaticParts, "automatico"), (manual, manualParts, "estrazione"),
    ] {
      if reps.isEmpty {
        if !written.isEmpty { findings.append("\(context): parte \(label) senza ripetizioni") }
        continue
      }
      let survived = reps.filter { $0.streamSurvivesRemount == true }.count
      let expected = "\(survived > 0 ? "sì" : "no") \(survived)/\(reps.count)"
      guard written.count == 1, let match = written[0].firstMatch(of: /(sì|no) (\d+)\/(\d+)/)
      else {
        findings.append("\(context) \(label): «\(written.joined(separator: " · "))» malformato")
        continue
      }
      if String(match.0) != expected {
        findings.append("\(context) \(label): scritto «\(match.0)», JSON «\(expected)»")
      }
    }
    return findings
  }

  /// «Identificatore persistito applicabile»: `sì (n/n)` se e solo se l'id è applicabile in
  /// tutte le ripetizioni di E05.
  static func persistedFindings(_ cell: String, reps: [EventRep], context: String) -> [String] {
    guard !reps.isEmpty else { return ["\(context): E05 assente dal JSON"] }
    let applicable = reps.filter(isApplicable).count
    let word = applicable == reps.count ? "sì" : "no"
    let expected = "\(word) (\(applicable)/\(reps.count))"
    return cell.hasPrefix(expected) ? [] : ["\(context): «\(cell)», JSON «\(expected)»"]
  }

  /// La provocazione: `H<n> (r/r): <flag k/r>, …` per ogni prova E06 della classe.
  static func provocationFindings(_ cell: String, trials: [EventTrial], context: String)
    -> [String]
  {
    var findings: [String] = []
    var written: [String: (reps: String, flags: String)] = [:]
    for part in cell.components(separatedBy: " · ") {
      guard let match = part.wholeMatch(of: /(H\d) \((\d+)\/(\d+)\): (.+)/) else {
        findings.append("\(context): «\(part)» malformato")
        continue
      }
      written[String(match.1)] = ("\(match.2)/\(match.3)", String(match.4))
    }
    let expectedKeys = trials.map { String($0.trialId.dropFirst(e06Prefix.count)) }
    findings += bijection(written.keys.sorted(), expectedKeys, context: context)
    for trial in trials {
      let key = String(trial.trialId.dropFirst(e06Prefix.count))
      guard let entry = written[key] else { continue }
      let total = trial.reps.count
      if entry.reps != "\(total)/\(total)" {
        findings.append("\(context) \(key): scritto (\(entry.reps)), JSON \(total) ripetizioni")
      }
      findings += compareFlags(
        entry.flags, expected: expectedFlagCounts(trial.reps.map(\.flags)), total: total,
        context: "\(context) \(key)")
    }
    return findings
  }

  /// Passo 6: § *Meccanismo di aggiornamento per classe* e § *Classi a supporto limitato*.
  static func mechanismFindings(_ document: String, _ measurement: ProbeKit.Measurement) -> [String]
  {
    var findings: [String] = []
    let title = mechanismSection
    let rows = table(title, header: mechanismHeader, in: document, findings: &findings).rows
    findings += bijection(
      rows.map { unquoted($0[0]) }, measurement.mechanisms.map(\.volumeClass),
      context: "§ \(title)")
    for mechanism in measurement.mechanisms {
      let name = mechanism.volumeClass
      let context = "§ \(title) \(name)"
      let stats = recomputedStats(name, in: measurement)
      let decision = MechanismRule.decide(stats: stats)
      if decision.mechanism != mechanism.mechanism || decision.limited != mechanism.limited
        || decision.reasons != mechanism.reasons
      {
        findings.append(
          "\(context): JSON \(mechanism.mechanism) \(mechanism.limited) \(mechanism.reasons), "
            + "ricalcolo \(decision.mechanism) \(decision.limited) \(decision.reasons)")
      }
      if let cost = measurement.enumeration.last(where: { $0.volumeClass == name }),
        percentile(cost.samplesMs, 95) != cost.p95Ms
      {
        findings.append("\(context): p95 del JSON diverso dal percentile dei campioni")
      }
      guard let row = rows.first(where: { unquoted($0[0]) == name }), row.count == 8 else {
        continue
      }
      let expected = [
        ("Consegna dal banco", render(stats.e01), row[1]),
        ("Consegna da altro processo", render(stats.e02), row[2]),
        ("Consegna da altro client", render(stats.e03), row[3]),
        ("Id persistito", "applicabile \(render(stats.e05))", row[4]),
        ("Enumerazione p95", stats.enumerationP95Ms.map { "\(decimal($0)) ms" } ?? "n/d", row[5]),
        ("Meccanismo", decision.mechanism, row[6]),
        ("Meccanismo nel JSON", mechanism.mechanism, row[6]),
        ("Supporto", mechanism.limited ? "**limitato**" : "completo", row[7]),
        ("Supporto ricalcolato", decision.limited ? "**limitato**" : "completo", row[7]),
      ]
      for (column, value, written) in expected where written != value {
        findings.append("\(context) «\(column)»: scritto «\(written)», atteso «\(value)»")
      }
    }

    guard let text = section(title, in: document),
      let list = subsection(limitedSubsection, in: text)
    else {
      return findings + ["§ \(title): manca § \(limitedSubsection)"]
    }
    var written: [String: (mechanism: String, reasons: [String])] = [:]
    for line in list.components(separatedBy: "\n") where line.hasPrefix("- `") {
      guard let match = line.wholeMatch(of: /- `([^`]+)` — `([^`]+)`: (.+)\./) else {
        findings.append("§ \(limitedSubsection): riga malformata «\(line)»")
        continue
      }
      let reasons = String(match.3).components(separatedBy: "; ").map(unquoted)
      written[String(match.1)] = (String(match.2), reasons)
    }
    let limited = measurement.mechanisms.filter(\.limited)
    findings += bijection(
      written.keys.sorted(), limited.map(\.volumeClass), context: "§ \(limitedSubsection)")
    for mechanism in limited {
      guard let entry = written[mechanism.volumeClass] else { continue }
      if entry.mechanism != mechanism.mechanism || entry.reasons != mechanism.reasons {
        findings.append(
          "§ \(limitedSubsection) \(mechanism.volumeClass): scritto \(entry.mechanism) "
            + "\(entry.reasons), JSON \(mechanism.mechanism) \(mechanism.reasons)")
      }
    }
    return findings
  }

  /// Passo 7: § *File non materializzati* e la tabella dei segnali.
  static func datalessFindings(_ document: String, _ measurement: ProbeKit.Measurement) -> [String]
  {
    var findings: [String] = []
    let title = datalessSection
    let rows = table(title, header: datalessHeader, in: document, findings: &findings).rows
    var written: [String: [String]] = [:]
    var rowKeys: [String] = []
    for row in rows where row.count == 5 {
      let tokens = quotedTokens(row[1])
      let policy = tokens.count == 2 ? tokens[1] : DatalessPolicy.default.rawValue
      guard tokens.count == 1 || (tokens.count == 2 && row[1].contains(" con ")) else {
        findings.append("§ \(title): operazione malformata «\(row[1])»")
        continue
      }
      let key = "\(unquoted(row[0]))/\(tokens[0])/\(policy)"
      rowKeys.append(key)
      written[key] = row
    }
    let keyed = measurement.dataless.map {
      ("\($0.volumeClass)/\($0.op)/\($0.policy.rawValue)", $0)
    }
    findings += bijection(rowKeys, keyed.map(\.0), context: "§ \(title)")
    for (key, trial) in keyed {
      guard let row = written[key] else { continue }
      let total = trial.reps.count
      let transferred = trial.reps.filter { $0.transferred == true }.count
      let expected = transferred > 0 ? "sì (\(transferred)/\(total))" : "no (0/\(total))"
      if row[2] != "\(total)" {
        findings.append("§ \(title) \(key) «Prove»: scritto «\(row[2])», JSON \(total)")
      }
      if row[3] != expected {
        findings.append(
          "§ \(title) \(key) «Trasferimento»: scritto «\(row[3])», JSON «\(expected)»")
      }
    }
    for volumeClass in Set(measurement.dataless.map(\.volumeClass)).sorted() {
      let reps = measurement.dataless.filter {
        $0.volumeClass == volumeClass && $0.op == readContentOp && $0.policy == .default
      }.flatMap(\.reps)
      if reps.isEmpty || !reps.allSatisfy({ $0.transferred == true }) {
        findings.append("§ \(title): \(readContentOp) non trasferito ovunque su \(volumeClass)")
      }
    }

    let signals = table(title, header: signalsHeader, in: document, findings: &findings).rows
    let signalKey: (String, String) -> String = { "\($0)/\($1)" }
    findings += bijection(
      signals.map { signalKey(unquoted($0[0]), unquoted($0[1])) },
      measurement.datalessSignals.map { signalKey($0.volumeClass, $0.signal) },
      context: "§ \(title) segnali")
    for signal in measurement.datalessSignals {
      guard
        let row = signals.first(where: {
          signalKey(unquoted($0[0]), unquoted($0[1]))
            == signalKey(signal.volumeClass, signal.signal)
        }), row.count == 4
      else { continue }
      let expected = [yesNo(signal.available), signal.value]
      if [row[2], row[3]] != expected {
        findings.append(
          "§ \(title) segnale \(signal.volumeClass)/\(signal.signal): scritto \([row[2], row[3]]), "
            + "JSON \(expected)")
      }
    }
    return findings
  }

  /// Passo 8: § *Matrice dei casi di FR-054* e la combinazione adottata.
  static func matrixFindings(_ document: String, _ measurement: ProbeKit.Measurement) -> [String] {
    var findings: [String] = []
    let title = matrixSection
    let best = IdentityCombination.best(trials: measurement.matrix)
    if measurement.adoptedCombination != best {
      findings.append(
        "misura: adoptedCombination \(measurement.adoptedCombination), ricalcolo \(best)")
    }
    let recomputed = recomputedLevels(measurement)
    if Set(recomputed.map { "\($0.volumeClass)/\($0.trialId)/\($0.level)" })
      != Set(measurement.matrixLevels.map { "\($0.volumeClass)/\($0.trialId)/\($0.level)" })
      || recomputed.count != measurement.matrixLevels.count
    {
      findings.append("misura: matrixLevels diverso dal ricalcolo con MatrixRule.level")
    }
    for (index, prd) in prdCases.enumerated()
    where ruleLevel(prdText: prd.level) != MatrixRule.prdLevel(row: index + 1) {
      findings.append("test: il livello PRD della riga \(index + 1) non è quello di MatrixRule")
    }

    guard let text = section(title, in: document) else {
      return findings + ["§ \(title): sezione assente"]
    }
    let combinationLines = text.components(separatedBy: "\n").filter {
      $0.hasPrefix(combinationPrefix)
    }
    if combinationLines.count != 1 {
      findings.append("§ \(title): \(combinationLines.count) righe «\(combinationPrefix)»")
    } else {
      let declared = combinationLines[0].components(separatedBy: " (")[0]
      let tokens = quotedTokens(declared).sorted()
      if tokens != measurement.adoptedCombination.sorted() || tokens != best.sorted() {
        findings.append(
          "§ \(title): combinazione scritta \(tokens), JSON \(measurement.adoptedCombination), "
            + "ricalcolo \(best)")
      }
    }

    let parsed = table(title, header: matrixHeader, in: document, findings: &findings)
    let expectedHeader =
      ["Caso", "Livello PRD"] + columnClasses.map(\.columnTitle) + ["Esito"]
    if !parsed.header.isEmpty, parsed.header != expectedHeader {
      findings.append("§ \(title): intestazione \(parsed.header), attesa \(expectedHeader)")
      return findings
    }
    let rows = parsed.rows
    if rows.count < prdCases.count {
      findings.append("§ \(title): \(rows.count) righe, meno delle \(prdCases.count) del PRD")
    }

    // Il livello per classe di un insieme di prove: il peggiore fra le varianti, dal JSON e dal
    // ricalcolo; `nil` se i due non coincidono o mancano.
    func levels(_ trialIds: Set<String>, _ volumeClass: String) -> String? {
      let fromJSON = MatrixRule.worst(
        measurement.matrixLevels.filter {
          trialIds.contains($0.trialId) && $0.volumeClass == volumeClass
        }.map(\.level))
      let fromRule = MatrixRule.worst(
        recomputed.filter { trialIds.contains($0.trialId) && $0.volumeClass == volumeClass }
          .map(\.level))
      return fromJSON == fromRule ? fromJSON : nil
    }

    for (index, row) in rows.enumerated() {
      let context = "§ \(title) riga \(index + 1)"
      let classLevels = Array(row[2..<(2 + columnClasses.count)])
      let outcome = row[2 + columnClasses.count]
      let trialIds: Set<String>
      let prdText: String
      if index < prdCases.count {
        let prd = prdCases[index]
        if row[0] != prd.text || row[1] != prd.level {
          findings.append("\(context): «\(row[0])» «\(row[1])», PRD «\(prd.text)» «\(prd.level)»")
        }
        trialIds = Set(measurement.matrix.filter { $0.row == index + 1 }.map(\.trialId))
        prdText = prd.level
        if trialIds.isEmpty { findings.append("\(context): nessuna prova nel JSON") }
      } else {
        let ids = quotedTokens(row[0]).filter { id in
          measurement.matrix.contains { $0.trialId == id }
        }
        guard ids.count == 1, let trial = measurement.matrix.first(where: { $0.trialId == ids[0] })
        else {
          findings.append("\(context): la riga aggiunta non nomina una sola prova del JSON")
          continue
        }
        trialIds = [ids[0]]
        prdText = prdCases[trial.row - 1].level
        if row[1] != prdText {
          findings.append("\(context): livello PRD «\(row[1])», PRD della riga «\(prdText)»")
        }
        if outcome != "aggiunta" {
          findings.append("\(context): esito «\(outcome)» per una riga oltre le 10 del PRD")
        }
        if !isAddedCase(ids[0], measurement) {
          findings.append(
            "\(context): \(ids[0]) non è una variante divergente né diverge fra classi")
        }
      }
      var measured: [String] = []
      for (volumeClass, written) in zip(columnClasses.map(\.rawValue), classLevels) {
        guard let level = levels(trialIds, volumeClass) else {
          findings.append(
            "\(context) \(volumeClass): livello del JSON assente o diverso dal ricalcolo")
          continue
        }
        measured.append(level)
        if written != level {
          findings.append("\(context) \(volumeClass): scritto «\(written)», JSON «\(level)»")
        }
      }
      if index < prdCases.count {
        let confirmed = measured.allSatisfy { $0 == ruleLevel(prdText: prdText) }
        let expected = confirmed ? "confermata" : "spostata"
        if outcome != expected {
          findings.append("\(context): esito «\(outcome)», atteso «\(expected)»")
        }
      }
    }

    let addedIds = rows.dropFirst(prdCases.count).flatMap { quotedTokens($0[0]) }
    for trialId in Set(measurement.matrix.map(\.trialId)).sorted()
    where isAddedCase(trialId, measurement) && !addedIds.contains(trialId) {
      findings.append("§ \(title): manca la riga aggiunta di \(trialId)")
    }
    return findings
  }

  /// Vero se la prova è una variante (M04, M08) con un livello diverso dall'altra variante su
  /// almeno una classe, oppure una prova unica della sua riga con livelli diversi fra classi.
  static func isAddedCase(_ trialId: String, _ measurement: ProbeKit.Measurement) -> Bool {
    guard let row = measurement.matrix.first(where: { $0.trialId == trialId })?.row else {
      return false
    }
    let levels = measurement.matrixLevels
    let siblings = Set(measurement.matrix.filter { $0.row == row }.map(\.trialId))
      .subtracting([trialId])
    func level(_ id: String, _ volumeClass: String) -> String? {
      levels.first { $0.trialId == id && $0.volumeClass == volumeClass }?.level
    }
    let classes = Set(levels.filter { $0.trialId == trialId }.map(\.volumeClass))
    if siblings.isEmpty {
      return Set(classes.compactMap { level(trialId, $0) }).count > 1
    }
    return siblings.contains { sibling in
      classes.contains { level(trialId, $0) != level(sibling, $0) }
    }
  }

  /// Passo 9: § *Primitive e classi non supportate*, con le due simmetrie.
  static func unsupportedFindings(_ document: String, _ measurement: ProbeKit.Measurement)
    -> [String]
  {
    var findings: [String] = []
    let title = unsupportedSection
    let rows = table(title, header: unsupportedHeader, in: document, findings: &findings).rows
    let primitiveByName = Dictionary(uniqueKeysWithValues: primitiveNames.map { ($1, $0) })
    let classElement = "classe di volume"

    var expected: [String: (outcome: String, check: (String) -> String?)] = [:]
    let pairs = Dictionary(grouping: measurement.identity) {
      "\($0.primitive.rawValue)|\($0.volumeClass)"
    }
    for (key, cells) in pairs {
      let verdicts = cells.flatMap(\.verdicts)
      guard !verdicts.isEmpty, !verdicts.contains(where: { $0.outcome == .sopravvive }) else {
        continue
      }
      let primitive = cells[0].primitive.rawValue
      let allMissing = verdicts.allSatisfy { $0.outcome == .nonDisponibile }
      expected[key] = (
        "non supportata",
        { proof in
          if !proof.contains("`\(primitive)`") { return "non nomina `\(primitive)`" }
          if allMissing,
            !proof.contains("`non-disponibile`")
              || !proof.contains("\(verdicts.count) ripetizioni su \(verdicts.count)")
          {
            return "non dichiara `non-disponibile` in \(verdicts.count) ripetizioni su "
              + "\(verdicts.count)"
          }
          return nil
        }
      )
    }
    for mechanism in measurement.mechanisms where mechanism.limited {
      let name = mechanism.mechanism
      expected["\(classElement)|\(mechanism.volumeClass)"] = (
        "supporto limitato",
        { $0.hasPrefix("`\(name)`") ? nil : "non comincia con il meccanismo `\(name)`" }
      )
    }

    var rowKeys: [String] = []
    for row in rows where row.count == 4 {
      let element = primitiveByName[row[0]]?.rawValue ?? row[0]
      let key = "\(element)|\(unquoted(row[1]))"
      rowKeys.append(key)
      guard let entry = expected[key] else { continue }
      if row[2] != entry.outcome {
        findings.append("§ \(title) \(key): esito «\(row[2])», atteso «\(entry.outcome)»")
      }
      if let problem = entry.check(row[3]) {
        findings.append("§ \(title) \(key): la prova \(problem)")
      }
    }
    findings += bijection(rowKeys, expected.keys.sorted(), context: "§ \(title)")
    findings += symmetryFindings(document, measurement)
    return findings
  }

  /// Le due simmetrie di AC-7: nessuna coppia con un `n/d` in § *Primitive* ha `k > 0`, e nessun
  /// livello `supportato` scritto nella matrice poggia su una primitiva `non-disponibile`.
  static func symmetryFindings(_ document: String, _ measurement: ProbeKit.Measurement) -> [String]
  {
    var findings: [String] = []
    var ignored: [String] = []
    let primitives = table(
      primitivesSection, header: primitivesHeader, in: document, findings: &ignored
    ).rows
    for row in primitives where row.count == 1 + columnClasses.count {
      for (index, volumeClass) in columnClasses.enumerated() {
        let fragments = row[index + 1].components(separatedBy: " · ")
        guard fragments.contains(where: { $0.hasSuffix(" n/d") }) else { continue }
        for fragment in fragments {
          if let match = fragment.firstMatch(of: /(\d+)\/\d+/), let count = Int(match.1), count > 0
          {
            findings.append(
              "simmetria AC-7: \(row[0]) su \(volumeClass.rawValue) è n/d e ha «\(fragment)»")
          }
        }
      }
    }

    let unavailable = Set(
      Dictionary(grouping: measurement.identity) { "\($0.primitive.rawValue)|\($0.volumeClass)" }
        .filter { _, cells in
          let verdicts = cells.flatMap(\.verdicts)
          return !verdicts.isEmpty && verdicts.allSatisfy { $0.outcome == .nonDisponibile }
        }.keys)
    let matrix = table(matrixSection, header: matrixHeader, in: document, findings: &ignored).rows
    for (index, row) in matrix.enumerated() where row.count == 3 + columnClasses.count {
      let trialIds =
        index < prdCases.count
        ? Set(measurement.matrix.filter { $0.row == index + 1 }.map(\.trialId))
        : Set(quotedTokens(row[0]))
      for (column, volumeClass) in columnClasses.map(\.rawValue).enumerated()
      where row[2 + column] == MatrixRule.supported {
        let reps = measurement.matrix.filter {
          trialIds.contains($0.trialId) && $0.volumeClass == volumeClass
        }.flatMap(\.reps)
        let unsound = reps.filter { rep in
          !rep.sidecarAccanto
            && !measurement.adoptedCombination.contains { primitive in
              rep.primitives[primitive] == .sopravvive
                && !unavailable.contains("\(primitive)|\(volumeClass)")
            }
        }
        if reps.isEmpty || !unsound.isEmpty {
          findings.append(
            "simmetria AC-7: riga \(index + 1) su \(volumeClass) è `supportato` senza via diretta "
              + "disponibile in \(unsound.count) ripetizioni")
        }
      }
    }
    return findings
  }

  /// Passo 10: un solo marcatore per ADR, e il testo di sostituzione se emendato.
  static func adrFindings(_ document: String, _ measurement: ProbeKit.Measurement) -> [String] {
    var findings: [String] = []
    for title in adrSections {
      guard let text = section(title, in: document) else {
        findings.append("§ \(title): sezione assente")
        continue
      }
      let confirmed = text.components(separatedBy: "**confermato**").count - 1
      let amended = text.components(separatedBy: "**emendato**").count - 1
      if confirmed + amended != 1 {
        findings.append(
          "§ \(title): \(confirmed) marcatori confermato e \(amended) emendato, atteso uno solo")
      }
      guard amended == 1 else { continue }
      let replacement = subsection(replacementSubsection, in: text)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard let replacement, !replacement.isEmpty else {
        findings.append("§ \(title): emendato senza § \(replacementSubsection)")
        continue
      }
      if title == adrSections[0] {
        for primitive in measurement.adoptedCombination
        where !replacement.contains("`\(primitive)`") {
          findings.append("§ \(title): il testo di sostituzione non nomina `\(primitive)`")
        }
      }
    }
    return findings
  }

  /// Gli indirizzi e-mail in `text`.
  static func emailAddresses(_ text: String) -> [String] {
    text.matches(of: /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/).map { String($0.0) }
  }

  // MARK: - Test sul documento versionato

  @Test("La misura versionata è unica, valida, non di prova e con volumi esterni fisici")
  func measurementIsValid() {
    #expect(Self.validityFindings(measurement) == [])
  }

  @Test("§ Configurazione coincide con i fatti dei volumi e cita la misura")
  func configurationMatches() {
    let findings = Self.configurationFindings(
      document, measurement, fileName: measurementFile.lastPathComponent)
    #expect(findings == [])
  }

  @Test("AC-2: ogni cella k/n di § Primitive è nel JSON, e ogni cella del JSON è nel documento")
  func primitivesMatch() {
    #expect(Self.primitivesFindings(document, measurement) == [])
  }

  @Test("AC-3: § Smontaggio, rimontaggio e cronologia coincide con E04, E05 ed E06")
  func eventsMatch() {
    #expect(Self.eventsFindings(document, measurement) == [])
  }

  @Test("AC-4: meccanismo e supporto limitato ricalcolati coincidono con documento e JSON")
  func mechanismMatches() {
    #expect(Self.mechanismFindings(document, measurement) == [])
  }

  @Test("AC-5: trasferimenti, controllo positivo O6 e segnali coincidono con il JSON")
  func datalessMatches() {
    #expect(Self.datalessFindings(document, measurement) == [])
  }

  @Test("AC-6: matrice di FR-054 e combinazione adottata coincidono con il JSON e il ricalcolo")
  func matrixMatches() {
    #expect(Self.matrixFindings(document, measurement) == [])
  }

  @Test("AC-7: l'elenco dei non supportati è completo, con le due simmetrie")
  func unsupportedMatches() {
    #expect(Self.unsupportedFindings(document, measurement) == [])
  }

  @Test("AC-6: ADR-011 e ADR-012 hanno un solo marcatore, e il testo di sostituzione se emendati")
  func adrMarkers() {
    #expect(Self.adrFindings(document, measurement) == [])
  }

  @Test("La misura e i documenti pubblicati non contengono un indirizzo e-mail")
  func noEmailAddresses() throws {
    let measurementText = try String(contentsOf: measurementFile, encoding: .utf8)
    #expect(Self.emailAddresses(measurementText) == [])
    for name in Self.publishedDocuments {
      let url = ProbePaths.packageRoot.appending(path: name, directoryHint: .notDirectory)
      let text = try String(contentsOf: url, encoding: .utf8)
      #expect(Self.emailAddresses(text) == [], "\(name)")
    }
  }

  // MARK: - Casi di controllo: un oracolo che non può fallire non dimostra niente

  /// `document` con la prima occorrenza di `old`, nella riga che comincia con `linePrefix`,
  /// sostituita da `new`.
  static func altering(_ document: String, line linePrefix: String, _ old: String, _ new: String)
    -> String
  {
    var lines = document.components(separatedBy: "\n")
    guard let index = lines.firstIndex(where: { $0.hasPrefix(linePrefix) }),
      let range = lines[index].range(of: old)
    else { return document }
    lines[index].replaceSubrange(range, with: new)
    return lines.joined(separator: "\n")
  }

  @Test("Controllo: una cella k/n alterata in § Primitive fa fallire il confronto")
  func alteredPrimitiveCellIsDetected() throws {
    let altered = Self.altering(document, line: "| identificatore di file |", "rin 5/5", "rin 4/5")
    try #require(altered != document)
    let findings = Self.primitivesFindings(altered, measurement)
    #expect(findings.count == 1)
    #expect(findings.first?.contains("A1-rename") == true)
  }

  @Test("Controllo: un meccanismo alterato in § Meccanismo fa fallire il confronto")
  func alteredMechanismIsDetected() throws {
    let altered = Self.altering(
      document, line: "| `apfs-local` | 5/5 |", "| notifiche |", "| riconciliazione-periodica |")
    try #require(altered != document)
    let findings = Self.mechanismFindings(altered, measurement)
    #expect(!findings.isEmpty)
    #expect(findings.allSatisfy { $0.contains("apfs-local") })
    #expect(findings.contains { $0.contains("«Meccanismo»") })
  }

  @Test("Controllo: le due simmetrie di AC-7 possono fallire")
  func symmetriesCanFail() throws {
    #expect(Self.symmetryFindings(document, measurement) == [])

    let altered = Self.altering(
      document, line: "| identificatore di documento |", "stesso n/d", "stesso 1/5")
    try #require(altered != document)
    #expect(Self.symmetryFindings(altered, measurement).count == 1)

    // M01 su ExFAT recuperato solo dall'identificatore di documento, che lì non è disponibile.
    var copy = measurement
    let index = try #require(
      copy.matrix.firstIndex {
        $0.volumeClass == VolumeClass.externalExFAT.rawValue && $0.row == 1
      })
    for rep in copy.matrix[index].reps.indices {
      copy.matrix[index].reps[rep].sidecarAccanto = false
      copy.matrix[index].reps[rep].primitives[Primitive.fileId.rawValue] = .perso
      copy.matrix[index].reps[rep].primitives[Primitive.documentId.rawValue] = .sopravvive
    }
    #expect(Self.symmetryFindings(document, copy).count == 1)
  }

  @Test("Controllo: una misura di prova, non valida o con un esterno virtuale è rifiutata")
  func testOnlyOrVirtualMeasurementIsRejected() throws {
    let exfat = try #require(
      measurement.volumes.firstIndex { $0.volumeClass == VolumeClass.externalExFAT.rawValue })
    let apfs = try #require(
      measurement.volumes.firstIndex { $0.volumeClass == VolumeClass.externalAPFS.rawValue })
    let variants: [(String, (inout ProbeKit.Measurement) -> Void)] = [
      ("testOnly", { $0.testOnly = true }),
      ("invalid", { $0.invalid = ["oracolo cieco: O6 su sync-gdrive"] }),
      ("disco interno", { $0.volumes[apfs].isInternal = true }),
      ("immagine disco", { $0.volumes[exfat].busProtocol = "Disk Image" }),
      ("BusProtocol assente", { $0.volumes[exfat].busProtocol = nil }),
      ("disco virtuale", { $0.volumes[apfs].virtualOrPhysical = "Virtual" }),
      ("esterno assente", { $0.volumes.remove(at: exfat) }),
    ]
    for (label, alter) in variants {
      var copy = measurement
      alter(&copy)
      #expect(!Self.validityFindings(copy).isEmpty, "\(label)")
    }
  }

  @Test("Controllo: un indirizzo e-mail nei documenti è rilevato, `$(whoami)@127.0.0.1` no")
  func emailDetectorCanFail() {
    #expect(Self.emailAddresses("GoogleDrive-nome@example.com/My Drive").count == 1)
    #expect(Self.emailAddresses(#"smbutil view "//$(whoami)@127.0.0.1""#) == [])
  }
}
