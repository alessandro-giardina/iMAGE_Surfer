import Foundation
import Testing

@testable import XMPKit

/// Oracolo eseguibile del documento del cancello n°3: ogni riga delle tabelle di `RESULT.md` deve
/// trovare la sua prova nel JSON versionato sotto `measurements/`, con conteggi identici, e ogni
/// prova, campo e cella del JSON deve avere la sua riga.
///
/// Ogni controllo è una funzione pura del testo del documento e della misura, che restituisce i
/// rilievi trovati: i test la applicano a `RESULT.md`, i casi di controllo a copie alterate in
/// memoria, per dimostrare che il confronto può fallire. Le attese vengono dal JSON decodificato
/// come `XMPMeasurement` e dal ricalcolo con `Adr013Rule.decide`, mai dal documento stesso.
/// Nessun conteggio ha tolleranza; un rilievo si corregge in `RESULT.md`, mai nel JSON.
///
/// La struttura (funzioni pure per sezione, tabelle lette dal titolo e dall'intestazione, casi di
/// controllo su copie in memoria) è quella di
/// `Spikes/02-fsevents-identity/Tests/ProbeKitTests/ResultTraceabilityTests.swift`; gli helper di
/// lettura sono copiati in `TestSupport.swift` (`ResultDocument`), non importati.
@Suite("Tracciabilità di RESULT.md sulla misura versionata")
struct ResultTraceabilityTests {
  static let resultURL = XMPPaths.packageRoot.appending(
    path: "RESULT.md", directoryHint: .notDirectory)

  // MARK: Titoli delle sezioni e intestazioni delle tabelle, come le fissa TASK-08

  static let configurationSection = "Configurazione"
  static let nameSection = "Nome del sidecar"
  static let rejectSection = "Scarto ed etichetta"
  static let unknownSection = "Campi sconosciuti"
  static let malformedSection = "Sidecar malformato"
  static let coordinatedSection = "Scrittore coordinato"
  static let uncoordinatedSection = "Scrittore non coordinato"
  static let interoperabilitySection = "Interoperabilità non misurata"
  static let adrSection = "Esito su ADR-013"

  /// La riga d'intestazione di una tabella con queste colonne.
  static func header(_ columns: [String]) -> String {
    "| " + columns.joined(separator: " | ") + " |"
  }

  static let configurationHeader = header(["Campo", "Valore"])
  static let trialHeader = header(["Prova", "Criterio", "Ripetizioni", "Riuscite", "Oracoli"])
  static let variantHeader = header(["Variante", "Atteso", "Osservato"])
  static let unknownHeader = header(["Campo", "Prove", "Sopravvissuto invariato"])
  static let coordinatedHeader = header([
    "Punto", "Strategia", "Contenuto", "Ripetizioni", "Nessun valore perso e nessun conflitto",
    "Valore perso o conflitto", "Attesa del coordinamento osservata",
  ])
  static let uncoordinatedHeader = header([
    "Punto", "Strategia", "Contenuto", "Ripetizioni", "Rilevata al controllo",
    "Rilevata alla sostituzione", "Rilevata dalla verifica", "Non rilevata", "Perdite silenziose",
    "Versione precedente recuperata integralmente", "Rilevata all'accesso successivo",
  ])

  /// La sezione di `RESULT.md` che contiene la riga di ciascuna prova di andata e ritorno.
  static let trialSections: [String: String] = [
    "R01-nome": nameSection,
    "R02-stessa-radice": nameSection,
    "R03-scarto-indipendente": rejectSection,
    "R04-etichetta-di-terzi": rejectSection,
    "R05-lettura-esterna": rejectSection,
    "R06-campi-sconosciuti": unknownSection,
    "R07-malformato": malformedSection,
  ]
  /// Le sezioni con una tabella delle prove, nell'ordine del documento.
  static let trialTableSections = [nameSection, rejectSection, unknownSection, malformedSection]
  /// La prova delle varianti lette da sidecar non scritti dal banco.
  static let externalReadTrial = "R05-lettura-esterna"
  /// La prova di 20 riscritture consecutive, che non ha le ripetizioni delle altre.
  static let unknownFieldsTrial = "R06-campi-sconosciuti"

  /// L'etichetta di `RESULT.md` per ciascun esito di `Adr013Rule`.
  static let outcomeLabels: [String: String] = [
    Adr013Rule.confirmed: "confermato",
    Adr013Rule.amended: "emendato",
    Adr013Rule.unsupportable: "non supportabile nella forma promessa",
  ]
  /// Il paragrafo `### <titolo>` che `RESULT.md` deve avere per ciascun esito, e solo per quello.
  static let outcomeParagraphs: [String: String] = [
    Adr013Rule.confirmed: "Testo confermato",
    Adr013Rule.amended: "Testo di sostituzione proposto",
    Adr013Rule.unsupportable: "Contratto ridotto da dichiarare all'utente",
  ]
  /// L'introduzione dell'elenco dei motivi in § Esito su ADR-013.
  static let reasonsIntroduction = "Motivi della regola"

  /// Le due frasi fisse di § Interoperabilità non misurata (TASK-08, AC-12).
  static let fixedSentences = [
    "Nessuno strumento reale è stato usato.",
    "L'interoperabilità con Bridge, Lightroom, darktable e digiKam — lettura di `foto.jpg.xmp` "
      + "e dell'etichetta `Reject` — resta non misurata.",
  ]
  static let realTools = ["Bridge", "Lightroom", "darktable", "digiKam"]
  /// Le parole che negano una frase, in minuscolo.
  static let negations: Set<String> = [
    "non", "né", "nessun", "nessuno", "nessuna", "mai", "senza",
  ]

  let document: String
  let measurementFile: URL
  let measurement: XMPMeasurement
  let currentManifestDigest: String

  init() throws {
    document = try String(contentsOf: Self.resultURL, encoding: .utf8)
    let names = try FileManager.default.contentsOfDirectory(
      atPath: XMPPaths.measurements.fileSystemPath)
    try #require(Self.measurementFileFindings(names) == [])
    let name = try #require(names.first { $0.hasSuffix(".json") })
    measurementFile = XMPPaths.measurements.appending(path: name, directoryHint: .notDirectory)
    measurement = try MeasurementWriter.load(XMPMeasurement.self, from: measurementFile)
    currentManifestDigest = try Fixtures.manifestDigest()
  }

  // MARK: - Piccoli strumenti

  /// Un rilievo se `actual` non è `expected` nella colonna `column`.
  static func compare(_ actual: String, _ expected: String, column: String, context: String)
    -> [String]
  {
    actual == expected ? [] : ["\(context): «\(column)» vale «\(actual)», atteso «\(expected)»"]
  }

  /// Un decimale con la virgola, arrotondato come nel documento: `55,2`.
  static func decimalComma(_ value: Double) -> String {
    String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
      .replacingOccurrences(of: ".", with: ",")
  }

  /// `sì` o `no`.
  static func yesNo(_ value: Bool) -> String { value ? "sì" : "no" }

  /// I nomi degli oracoli delle ripetizioni di `trial`, nell'ordine della prima comparsa.
  static func checkNames(_ trial: RoundtripTrial) -> [String] {
    var names: [String] = []
    for rep in trial.reps {
      for check in rep.checks where !names.contains(check.name) { names.append(check.name) }
    }
    return names
  }

  // MARK: - Passo 1: l'unica misura versionata

  /// Rilievi se `measurements/` non contiene esattamente un file JSON (i file nascosti non
  /// contano).
  static func measurementFileFindings(_ names: [String]) -> [String] {
    let visible = names.filter { !$0.hasPrefix(".") }.sorted()
    var findings: [String] = []
    if visible.count != 1 {
      findings.append("measurements/: \(visible.count) file invece di uno solo: \(visible)")
    }
    for name in visible where !name.hasSuffix(".json") {
      findings.append("measurements/: \(name) non è un JSON")
    }
    return findings
  }

  /// Rilievi se `measurementId` non è valido o non è il nome del file.
  static func identityFindings(_ m: XMPMeasurement, fileName: String) -> [String] {
    var findings: [String] = []
    if !isValidMeasurementId(m.measurementId) {
      findings.append("measurementId «\(m.measurementId)» non valido")
    }
    if fileName != "\(m.measurementId).json" {
      findings.append("il file \(fileName) non porta il measurementId «\(m.measurementId)»")
    }
    return findings
  }

  // MARK: - Passo 2: una funzione pura per sezione

  /// Come una riga di § Configurazione deve corrispondere all'attesa.
  enum Match {
    case equals, prefix, contains
  }

  /// § Configurazione: `measurementId`, JSON versionato, host, digest del manifest (uguale anche
  /// a quello corrente delle fixture), ripetizioni, grazia, inizio e durata; ogni cella del JSON
  /// con `repetitions` ripetizioni.
  static func configurationFindings(
    _ document: String, _ m: XMPMeasurement, fileName: String, currentManifestDigest: String
  ) -> [String] {
    var findings: [String] = []
    let context = "§ \(configurationSection)"
    let table = ResultDocument.table(
      configurationSection, header: configurationHeader, in: document, findings: &findings)

    let trialRepetitions = Set(
      m.roundtrip.filter { $0.id != unknownFieldsTrial }.map(\.reps.count))
    if trialRepetitions.count != 1 {
      findings.append(
        "\(context): ripetizioni delle prove non uniformi nel JSON: \(trialRepetitions.sorted())")
    }
    let perTrial = trialRepetitions.count == 1 ? "\(trialRepetitions.first ?? 0)" : "?"
    let expected: [(field: String, match: Match, text: String)] = [
      ("`measurementId`", .equals, "`\(m.measurementId)`"),
      ("JSON versionato", .equals, "[`measurements/\(fileName)`](measurements/\(fileName))"),
      ("Host: modello", .equals, m.host.model),
      ("Host: macOS", .equals, "`\(m.host.osVersion)`"),
      ("Host: build di macOS", .equals, m.host.osBuild),
      ("Host: uid", .equals, "\(m.host.uid)"),
      ("Volume", .contains, "APFS"),
      ("Volume", .contains, ".data/lavoro/\(m.measurementId)/"),
      ("Digest del manifest delle fixture", .prefix, "`\(m.fixturesManifestDigest)` "),
      (
        "Ripetizioni per prova", .equals,
        "\(perTrial) per `R01`…`R05` e `R07`; `R06` è una prova di \(m.unknownFieldTrials) "
          + "riscritture consecutive"
      ),
      ("Prove per campo sconosciuto", .equals, "\(m.unknownFieldTrials)"),
      ("Ripetizioni per cella", .prefix, "\(m.repetitions), per \(m.interference.count) celle"),
      ("Grazia", .prefix, "\(m.graceMs) ms "),
      ("Inizio", .equals, m.startedAt),
      ("Durata", .equals, "\(decimalComma(m.durationSeconds)) s"),
    ]
    var fields: [String] = []
    for field in expected.map(\.field) where !fields.contains(field) { fields.append(field) }
    findings += ResultDocument.bijection(
      table.rows.map { $0[0] }, fields, context: context)
    for row in table.rows {
      for item in expected where item.field == row[0] {
        let value = row[1]
        let ok: Bool
        switch item.match {
        case .equals: ok = value == item.text
        case .prefix: ok = value.hasPrefix(item.text)
        case .contains: ok = value.contains(item.text)
        }
        if !ok {
          findings.append(
            "\(context): «\(row[0])» vale «\(value)», atteso \(item.match) «\(item.text)»")
        }
      }
    }

    if m.fixturesManifestDigest != currentManifestDigest {
      findings.append(
        "\(context): digest del manifest \(m.fixturesManifestDigest) diverso da quello corrente "
          + "delle fixture \(currentManifestDigest)")
    }
    for cell in m.interference where cell.reps.count != m.repetitions {
      findings.append(
        "\(context): la cella \(cell.id) ha \(cell.reps.count) ripetizioni invece di "
          + "\(m.repetitions)")
    }
    return findings
  }

  /// § Nome del sidecar, § Scarto ed etichetta, § Campi sconosciuti e § Sidecar malformato: per
  /// `R01`…`R07`, criterio, ripetizioni, riuscite e oracoli uguali al JSON, nella sezione attesa;
  /// le varianti di `R05` con atteso e osservato uguali al `Check` corrispondente.
  static func roundtripFindings(_ document: String, _ m: XMPMeasurement) -> [String] {
    var findings: [String] = []
    var rows: [(section: String, cells: [String])] = []
    for section in trialTableSections {
      let table = ResultDocument.table(
        section, header: trialHeader, in: document, findings: &findings)
      rows += table.rows.map { (section, $0) }
    }
    findings += ResultDocument.bijection(
      rows.map { ResultDocument.unquoted($0.cells[0]) }, m.roundtrip.map(\.id),
      context: "§ prove di andata e ritorno")
    for (section, cells) in rows {
      let id = ResultDocument.unquoted(cells[0])
      guard let trial = m.roundtrip.first(where: { $0.id == id }) else { continue }
      let context = "§ \(section): \(id)"
      if let expectedSection = trialSections[id], expectedSection != section {
        findings.append("\(context): la riga sta in § \(section), attesa in § \(expectedSection)")
      }
      findings += compare(cells[1], trial.criterion, column: "Criterio", context: context)
      findings += compare(
        cells[2], "\(trial.reps.count)", column: "Ripetizioni", context: context)
      findings += compare(
        cells[3], "\(trial.reps.filter(\.ok).count)", column: "Riuscite", context: context)
      let oracles = ResultDocument.quotedTokens(cells[4])
      if oracles != checkNames(trial) {
        findings.append(
          "\(context): «Oracoli» \(oracles), attesi \(checkNames(trial)) dal JSON")
      }
    }
    return findings + variantFindings(document, m)
  }

  /// La tabella delle varianti di `R05`: una riga per oracolo, atteso e osservato uguali in ogni
  /// ripetizione e uguali al documento.
  static func variantFindings(_ document: String, _ m: XMPMeasurement) -> [String] {
    let context = "§ \(rejectSection), varianti di \(externalReadTrial)"
    guard let trial = m.roundtrip.first(where: { $0.id == externalReadTrial }) else {
      return ["\(context): prova assente dalla misura"]
    }
    var findings: [String] = []
    var expected: [String: (expected: String, observed: String)] = [:]
    for rep in trial.reps {
      for check in rep.checks {
        if let known = expected[check.name] {
          if known != (check.expected, check.observed) {
            findings.append("\(context): \(check.name) cambia fra le ripetizioni nel JSON")
          }
        } else {
          expected[check.name] = (check.expected, check.observed)
        }
      }
    }
    let table = ResultDocument.table(
      rejectSection, header: variantHeader, in: document, findings: &findings)
    findings += ResultDocument.bijection(
      table.rows.map { ResultDocument.unquoted($0[0]) }, checkNames(trial), context: context)
    for row in table.rows {
      let name = ResultDocument.unquoted(row[0])
      guard let check = expected[name] else { continue }
      findings += compare(
        ResultDocument.unquoted(row[1]), check.expected, column: "Atteso",
        context: "\(context): \(name)")
      findings += compare(
        ResultDocument.unquoted(row[2]), check.observed, column: "Osservato",
        context: "\(context): \(name)")
    }
    return findings
  }

  /// § Campi sconosciuti: una riga per chiave, con prove e `survived/trials` uguali al JSON, in
  /// entrambe le direzioni.
  static func unknownFieldFindings(_ document: String, _ m: XMPMeasurement) -> [String] {
    var findings: [String] = []
    let context = "§ \(unknownSection)"
    let table = ResultDocument.table(
      unknownSection, header: unknownHeader, in: document, findings: &findings)
    findings += ResultDocument.bijection(
      table.rows.map { ResultDocument.unquoted($0[0]) }, m.unknownFields.map(\.field),
      context: context)
    for row in table.rows {
      let key = ResultDocument.unquoted(row[0])
      guard let field = m.unknownFields.first(where: { $0.field == key }) else { continue }
      findings += compare(row[1], "\(field.trials)", column: "Prove", context: "\(context): \(key)")
      findings += compare(
        row[2], "\(field.survived)/\(field.trials)", column: "Sopravvissuto invariato",
        context: "\(context): \(key)")
    }
    return findings
  }

  /// § Sidecar malformato: file, motivo testuale uguale a `malformed.reason` senza spazi ai bordi,
  /// `rewritten = false`, `unchanged = true`, residui, e la riga `MALFORMATO`.
  static func malformedFindings(_ document: String, _ m: XMPMeasurement) -> [String] {
    let context = "§ \(malformedSection)"
    guard let text = ResultDocument.section(malformedSection, in: document) else {
      return ["\(context): sezione assente"]
    }
    guard m.malformed.count == 1, let result = m.malformed.first else {
      return ["\(context): la misura ha \(m.malformed.count) sidecar malformati, atteso uno"]
    }
    var findings: [String] = []
    if result.rewritten { findings.append("\(context): il JSON dice rewritten = true") }
    if !result.unchanged { findings.append("\(context): il JSON dice unchanged = false") }
    let expected: [(label: String, value: String)] = [
      ("file", "`\(result.file)`"),
      ("motivo", "`\(result.reason.trimmingCharacters(in: .whitespacesAndNewlines))`"),
      ("riscritto", yesNo(result.rewritten)),
      ("byte per byte identico", yesNo(result.unchanged)),
      (
        "residui",
        result.leftovers.isEmpty
          ? "nessuno" : result.leftovers.map { "`\($0)`" }.joined(separator: ", ")
      ),
    ]
    for item in expected {
      let values = ResultDocument.bulletValues(item.label, in: text)
      guard values.count == 1, let value = values.first else {
        findings.append("\(context): \(values.count) voci «\(item.label)», attesa una")
        continue
      }
      findings += compare(value, item.value, column: item.label, context: context)
    }
    let line = TerminalLine.malformed(result)
    if !text.contains("`\(line)`") {
      findings.append("\(context): manca la riga a terminale «\(line)»")
    }
    return findings
  }

  /// Rilievi comuni alle due tabelle delle intrusioni: le 16 celle della modalità `mode` presenti
  /// nel JSON una sola volta, una riga per cella in entrambe le direzioni, e ogni colonna da
  /// `Ripetizioni` in poi uguale a `expected(cell)`.
  static func interferenceFindings(
    _ document: String, _ m: XMPMeasurement, mode: WriterMode, section: String, header: String,
    expected: (InterferenceCell) -> [String]
  ) -> [String] {
    var findings: [String] = []
    let context = "§ \(section)"
    let cells = m.interference.filter { $0.mode == mode.rawValue }
    func key(_ point: String, _ strategy: String, _ content: String) -> String {
      "\(point)/\(strategy)/\(content)"
    }
    let cellKeys = cells.map { key($0.point, $0.strategy, $0.content) }
    for point in WritePoint.allCases {
      for strategy in ReplaceStrategy.allCases {
        for content in WriterContent.allCases {
          let id = key(point.rawValue, strategy.rawValue, content.rawValue)
          if !cellKeys.contains(id) {
            findings.append("\(context): la misura non ha la cella \(mode.rawValue)/\(id)")
          }
        }
      }
    }
    for id in Dictionary(grouping: cellKeys, by: { $0 }).filter({ $0.value.count > 1 }).keys
      .sorted()
    {
      findings.append("\(context): la cella \(mode.rawValue)/\(id) è ripetuta nel JSON")
    }

    let table = ResultDocument.table(section, header: header, in: document, findings: &findings)
    let rowKey = { (row: [String]) in
      key(
        ResultDocument.unquoted(row[0]), ResultDocument.unquoted(row[1]),
        ResultDocument.unquoted(row[2]))
    }
    findings += ResultDocument.bijection(table.rows.map(rowKey), cellKeys, context: context)
    for row in table.rows {
      let id = rowKey(row)
      guard let cell = cells.first(where: { key($0.point, $0.strategy, $0.content) == id }) else {
        continue
      }
      let values = ["\(cell.reps.count)"] + expected(cell)
      for (offset, value) in values.enumerated() {
        let column = offset + 3
        findings += compare(
          row[column], value, column: table.header[column], context: "\(context): \(cell.id)")
      }
    }
    return findings
  }

  /// § Scrittore coordinato, ricalcolato dal JSON: «nessun valore perso e nessun conflitto»,
  /// il complemento, e l'attesa osservata a P2 e P3 (`—` a P1 e P4).
  static func coordinatedFindings(_ document: String, _ m: XMPMeasurement) -> [String] {
    interferenceFindings(
      document, m, mode: .coordinata, section: coordinatedSection, header: coordinatedHeader
    ) { cell in
      let clean = cell.reps.filter {
        !$0.conflictDeclared && $0.finalHasBenchValue && $0.finalHasWriterMark
      }.count
      let window = [WritePoint.betweenCheckAndReplace, .betweenReplaceAndVerify].map(\.rawValue)
      let waited =
        window.contains(cell.point)
        ? "\(cell.reps.filter { $0.coordinationWaitObserved == true }.count)" : "—"
      return ["\(clean)", "\(cell.reps.count - clean)", waited]
    }
  }

  /// § Scrittore non coordinato, ricalcolato dal JSON: conteggi per `detection`, `silentLoss`,
  /// versione precedente `recuperata` e `nextAccessDetected == true`. Un valore di `detection`
  /// fuori dalle quattro colonne è un rilievo.
  static func uncoordinatedFindings(_ document: String, _ m: XMPMeasurement) -> [String] {
    var findings: [String] = []
    for cell in m.interference where cell.mode == WriterMode.nonCoordinata.rawValue {
      for rep in cell.reps where !InterferenceRep.detectionValues.contains(rep.detection) {
        findings.append(
          "§ \(uncoordinatedSection): \(cell.id) #\(rep.rep) ha detection «\(rep.detection)»")
      }
    }
    return findings
      + interferenceFindings(
        document, m, mode: .nonCoordinata, section: uncoordinatedSection,
        header: uncoordinatedHeader
      ) { cell in
        InterferenceRep.detectionValues.map { level in
          "\(cell.reps.filter { $0.detection == level }.count)"
        } + [
          "\(cell.reps.filter(\.silentLoss).count)",
          "\(cell.reps.filter { $0.previousRecovered == "recuperata" }.count)",
          "\(cell.reps.filter { $0.nextAccessDetected == true }.count)",
        ]
      }
  }

  /// § Esito su ADR-013: una sola riga `ADR-013: **…**`, con l'etichetta di
  /// `Adr013Rule.decide(json)` e di `json.decision`; il JSON uguale al ricalcolo; ogni motivo del
  /// JSON nell'elenco dei motivi, in entrambe le direzioni; il paragrafo dell'esito, e solo quello.
  static func adrFindings(_ document: String, _ m: XMPMeasurement) -> [String] {
    var findings: [String] = []
    let context = "§ \(adrSection)"
    let recomputed = Adr013Rule.decide(m)
    if recomputed.outcome != m.decision.outcome {
      findings.append(
        "\(context): decision.outcome del JSON «\(m.decision.outcome)», ricalcolato "
          + "«\(recomputed.outcome)»")
    }
    if recomputed.reasons != m.decision.reasons {
      findings.append("\(context): i motivi del JSON non sono quelli ricalcolati")
    }
    let expectedLabel = outcomeLabels[recomputed.outcome] ?? recomputed.outcome

    let markers = document.components(separatedBy: "\n").compactMap { line in
      line.wholeMatch(of: /ADR-013: \*\*(.+)\*\*/).map { String($0.1) }
    }
    if markers.count != 1 {
      findings.append("\(context): \(markers.count) righe «ADR-013: **…**», attesa una")
    }
    for label in markers where label != expectedLabel {
      findings.append(
        "\(context): esito «\(label)», atteso «\(expectedLabel)» da Adr013Rule.decide")
    }
    for label in markers where label != outcomeLabels[m.decision.outcome] {
      findings.append(
        "\(context): esito «\(label)» diverso da decision.outcome «\(m.decision.outcome)»")
    }
    for label in outcomeLabels.values.sorted()
    where label != expectedLabel && document.contains("**\(label)**") {
      findings.append("\(context): il documento dichiara anche l'esito **\(label)**")
    }

    guard let text = ResultDocument.section(adrSection, in: document) else {
      return findings + ["\(context): sezione assente"]
    }
    if !text.components(separatedBy: "\n").contains("ADR-013: **\(expectedLabel)**") {
      findings.append("\(context): la riga «ADR-013: **\(expectedLabel)**» non sta nella sezione")
    }
    if let reasons = ResultDocument.bulletList(after: reasonsIntroduction, in: text) {
      findings += ResultDocument.bijection(
        reasons, m.decision.reasons, context: "\(context), motivi")
    } else {
      findings.append("\(context): manca l'elenco «\(reasonsIntroduction)»")
    }
    for (outcome, title) in outcomeParagraphs.sorted(by: { $0.key < $1.key }) {
      let body = ResultDocument.subsection(title, in: text)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let present = !(body ?? "").isEmpty
      if outcome == recomputed.outcome, !present {
        findings.append("\(context): esito \(expectedLabel) senza il paragrafo «\(title)»")
      } else if outcome != recomputed.outcome, body != nil {
        findings.append("\(context): paragrafo «\(title)» con l'esito \(expectedLabel)")
      }
    }
    return findings
  }

  /// § Interoperabilità non misurata: le due frasi fisse e i quattro strumenti; in tutto il
  /// documento, nessuna frase con una forma di «imitare» senza una negazione.
  static func interoperabilityFindings(_ document: String) -> [String] {
    let context = "§ \(interoperabilitySection)"
    guard let text = ResultDocument.section(interoperabilitySection, in: document) else {
      return ["\(context): sezione assente"]
    }
    var findings: [String] = []
    for sentence in fixedSentences where !text.contains(sentence) {
      findings.append("\(context): manca la frase fissa «\(sentence)»")
    }
    for tool in realTools where !text.contains(tool) {
      findings.append("\(context): non nomina \(tool)")
    }
    return findings + imitationFindings(document)
  }

  /// Le frasi di `document` che contengono una forma di «imitare» (`imita`, `imitazione`, …)
  /// senza una negazione nella stessa frase. Una frase finisce a `.`, `!`, `?`, `;` o `:` seguiti
  /// da uno spazio o dalla fine della riga.
  /// I confini di parola sono quelli semplici, così che `un'imitazione` conti.
  static func imitationFindings(_ document: String) -> [String] {
    var findings: [String] = []
    for (index, line) in document.components(separatedBy: "\n").enumerated() {
      for sentence in line.split(separator: /[.!?;:](?=\s|$)/) {
        guard sentence.contains(/\bimit\w*/.ignoresCase().wordBoundaryKind(.simple)) else {
          continue
        }
        let words = Set(sentence.lowercased().matches(of: /\w+/).map { String($0.0) })
        if words.isDisjoint(with: negations) {
          findings.append(
            "riga \(index + 1): «\(sentence.trimmingCharacters(in: .whitespaces))» presenta lo "
              + "scrittore simulato come imitazione")
        }
      }
    }
    return findings
  }

  // MARK: - Passo 3: test sul documento versionato

  @Test("La misura versionata è unica, con un measurementId valido uguale al nome del file")
  func measurementIsUniqueAndNamed() throws {
    let names = try FileManager.default.contentsOfDirectory(
      atPath: XMPPaths.measurements.fileSystemPath)
    #expect(Self.measurementFileFindings(names) == [])
    #expect(Self.identityFindings(measurement, fileName: measurementFile.lastPathComponent) == [])
  }

  @Test("§ Configurazione coincide con il JSON e con il manifest corrente delle fixture")
  func configurationMatches() {
    let findings = Self.configurationFindings(
      document, measurement, fileName: measurementFile.lastPathComponent,
      currentManifestDigest: currentManifestDigest)
    #expect(findings == [])
  }

  @Test("AC-3…AC-9: ogni riga delle prove R01…R07 e ogni variante di R05 coincidono con il JSON")
  func roundtripRowsMatch() {
    #expect(Self.roundtripFindings(document, measurement) == [])
  }

  @Test("AC-8: § Campi sconosciuti coincide con il JSON in entrambe le direzioni")
  func unknownFieldRowsMatch() {
    #expect(Self.unknownFieldFindings(document, measurement) == [])
  }

  @Test("AC-9: § Sidecar malformato riporta il motivo del JSON, non riscritto e invariato")
  func malformedSectionMatches() {
    #expect(Self.malformedFindings(document, measurement) == [])
  }

  @Test("AC-10: § Scrittore coordinato coincide con il ricalcolo dal JSON, 16 righe")
  func coordinatedRowsMatch() {
    #expect(Self.coordinatedFindings(document, measurement) == [])
  }

  @Test("AC-11: § Scrittore non coordinato coincide con il ricalcolo dal JSON, 16 righe")
  func uncoordinatedRowsMatch() {
    #expect(Self.uncoordinatedFindings(document, measurement) == [])
  }

  @Test("AC-13: l'esito su ADR-013 coincide con Adr013Rule.decide e con il JSON")
  func adrOutcomeMatches() {
    #expect(Self.adrFindings(document, measurement) == [])
  }

  @Test("AC-12: frasi fisse, quattro strumenti, e nessuna frase presenta l'imitazione")
  func interoperabilityIsDeclared() {
    #expect(Self.interoperabilityFindings(document) == [])
  }

  // MARK: - Passo 4: casi di controllo, perché un oracolo che non può fallire non dimostra niente

  /// `text` con l'unica occorrenza di `old` sostituita da `new`; il test si ferma se `old` non
  /// compare esattamente una volta.
  static func replacingOnce(_ text: String, _ old: String, _ new: String) throws -> String {
    let parts = text.components(separatedBy: old)
    try #require(parts.count == 2, "«\(old)» compare \(parts.count - 1) volte")
    return parts.joined(separator: new)
  }

  @Test("Controllo: un conteggio di § Scrittore non coordinato aumentato di 1 è rilevato")
  func alteredUncoordinatedCountIsDetected() throws {
    let altered = try Self.replacingOnce(
      document,
      "| `P2-fra-controllo-e-sostituzione` | `rename` | `conserva` | 20 | 0 | 0 | 0 | 20 | 20 | 0 "
        + "| 0 |",
      "| `P2-fra-controllo-e-sostituzione` | `rename` | `conserva` | 20 | 0 | 0 | 0 | 20 | 21 | 0 "
        + "| 0 |")
    let findings = Self.uncoordinatedFindings(altered, measurement)
    #expect(findings.count == 1)
    #expect(
      findings.first?.contains(
        "non-coordinata/P2-fra-controllo-e-sostituzione/rename/conserva: «Perdite silenziose»")
        == true)
  }

  @Test("Controllo: una riga di § Campi sconosciuti rimossa è rilevata")
  func removedUnknownFieldRowIsDetected() throws {
    let altered = try Self.replacingOnce(document, "| `dc:title` | 20 | 20/20 |\n", "")
    #expect(
      Self.unknownFieldFindings(altered, measurement) == [
        "§ Campi sconosciuti: manca la riga di dc:title"
      ])
  }

  @Test("Controllo: l'esito su ADR-013 cambiato è rilevato")
  func alteredAdrOutcomeIsDetected() throws {
    let altered = try Self.replacingOnce(
      document, "\nADR-013: **emendato**\n", "\nADR-013: **confermato**\n")
    let findings = Self.adrFindings(altered, measurement)
    #expect(findings.contains { $0.contains("esito «confermato», atteso «emendato»") })
    #expect(findings.contains { $0.contains("diverso da decision.outcome «emendato»") })
  }

  @Test("Controllo: la frase su Bridge rimossa è rilevata")
  func removedBridgeSentenceIsDetected() throws {
    let altered = try Self.replacingOnce(document, Self.fixedSentences[1], "")
    let findings = Self.interoperabilityFindings(altered)
    #expect(
      findings.contains { $0.contains("manca la frase fissa «L'interoperabilità con Bridge") })
    #expect(findings.contains("§ Interoperabilità non misurata: non nomina Bridge"))
  }

  @Test("Controllo: una cella in più nel JSON senza riga è rilevata, e così una cella mancante")
  func extraJsonCellIsDetected() throws {
    let template = try #require(
      measurement.interference.first { $0.mode == WriterMode.nonCoordinata.rawValue })
    var extra = measurement
    extra.interference.append(
      InterferenceCell(
        mode: template.mode, point: "P5-dopo-la-chiusura", strategy: template.strategy,
        content: template.content, reps: template.reps))
    #expect(
      Self.uncoordinatedFindings(document, extra) == [
        "§ Scrittore non coordinato: manca la riga di "
          + "P5-dopo-la-chiusura/\(template.strategy)/\(template.content)"
      ])

    var missing = measurement
    missing.interference.removeAll {
      $0.id == "coordinata/P3-fra-sostituzione-e-verifica/swap/cieco"
    }
    let findings = Self.coordinatedFindings(document, missing)
    #expect(findings.count == 2)
    #expect(findings.allSatisfy { $0.contains("P3-fra-sostituzione-e-verifica/swap/cieco") })
  }

  @Test("Controllo: measurements/ vuota, con due JSON o con un file non JSON è rifiutata")
  func measurementFileChecksCanFail() {
    let name = measurementFile.lastPathComponent
    #expect(Self.measurementFileFindings([name, ".DS_Store"]) == [])
    #expect(Self.measurementFileFindings([]).count == 1)
    #expect(Self.measurementFileFindings([name, "altra.json"]).count == 1)
    #expect(
      Self.measurementFileFindings(["misura.txt"]) == ["measurements/: misura.txt non è un JSON"])

    var invalid = measurement
    invalid.measurementId = "xmp-roundtrip-oggi"
    #expect(Self.identityFindings(invalid, fileName: "xmp-roundtrip-oggi.json").count == 1)
    #expect(Self.identityFindings(measurement, fileName: "altro.json").count == 1)
  }

  @Test("Controllo: § Configurazione rileva digest, grazia, durata e manifest corrente alterati")
  func configurationChecksCanFail() throws {
    let name = measurementFile.lastPathComponent
    func findings(_ text: String, digest: String? = nil) -> [String] {
      Self.configurationFindings(
        text, measurement, fileName: name, currentManifestDigest: digest ?? currentManifestDigest)
    }
    let digest = measurement.fixturesManifestDigest
    let alterations: [(label: String, old: String, new: String, field: String)] = [
      ("digest", "| `\(digest)` (", "| `\(String(digest.reversed()))` (", "Digest del manifest"),
      ("grazia", "| Grazia | 200 ms", "| Grazia | 250 ms", "«Grazia»"),
      ("durata", "| Durata | 55,2 s |", "| Durata | 55,3 s |", "«Durata»"),
      ("uid", "| Host: uid | 502 |", "| Host: uid | 501 |", "«Host: uid»"),
      ("riga rimossa", "| Inizio | 2026-12-02T09:17:09Z |\n", "", "manca la riga di Inizio"),
    ]
    for item in alterations {
      let result = findings(try Self.replacingOnce(document, item.old, item.new))
      #expect(result.count == 1, "\(item.label)")
      #expect(result.first?.contains(item.field) == true, "\(item.label)")
    }
    #expect(findings(document, digest: String(repeating: "0", count: 64)).count == 1)

    var short = measurement
    short.interference[0].reps.removeLast()
    let shortFindings = Self.configurationFindings(
      document, short, fileName: name, currentManifestDigest: currentManifestDigest)
    #expect(shortFindings.count == 1)
    #expect(shortFindings.first?.contains("19 ripetizioni invece di 20") == true)
  }

  @Test("Controllo: riuscite, oracoli, sezione e varianti di R05 alterati sono rilevati")
  func roundtripChecksCanFail() throws {
    let r03 = try #require(
      document.components(separatedBy: "\n").first { $0.hasPrefix("| `R03-scarto-indipendente` |") }
    )
    let riuscite = try Self.replacingOnce(
      document, r03, r03.replacingOccurrences(of: "| 5 | 5 |", with: "| 5 | 4 |"))
    #expect(
      Self.roundtripFindings(riuscite, measurement) == [
        "§ Scarto ed etichetta: R03-scarto-indipendente: «Riuscite» vale «4», atteso «5»"
      ])

    let oracles = try Self.replacingOnce(
      document, r03, r03.replacingOccurrences(of: ", `esito-rimozione`", with: ""))
    let oracleFindings = Self.roundtripFindings(oracles, measurement)
    #expect(oracleFindings.count == 1)
    #expect(oracleFindings.first?.contains("R03-scarto-indipendente: «Oracoli»") == true)

    let moved = try Self.replacingOnce(
      try Self.replacingOnce(document, r03 + "\n", ""), "| `R01-nome` |", r03 + "\n| `R01-nome` |")
    #expect(
      Self.roundtripFindings(moved, measurement) == [
        "§ Nome del sidecar: R03-scarto-indipendente: la riga sta in § Nome del sidecar, "
          + "attesa in § Scarto ed etichetta"
      ])

    let variant = try Self.replacingOnce(
      document, "| `minuscolo` | `non-scartata` | `non-scartata` |",
      "| `minuscolo` | `non-scartata` | `scartata` |")
    #expect(
      Self.roundtripFindings(variant, measurement) == [
        "§ Scarto ed etichetta, varianti di R05-lettura-esterna: minuscolo: «Osservato» vale "
          + "«scartata», atteso «non-scartata»"
      ])

    var copy = measurement
    let r05 = try #require(copy.roundtrip.firstIndex { $0.id == Self.externalReadTrial })
    copy.roundtrip[r05].reps[2].checks[4].observed = "scartata"
    let jsonFindings = Self.roundtripFindings(document, copy)
    #expect(jsonFindings.count == 1)
    #expect(jsonFindings.first?.contains("minuscolo cambia fra le ripetizioni") == true)
  }

  @Test("Controllo: § Campi sconosciuti rileva un conteggio alterato nel documento o nel JSON")
  func unknownFieldChecksCanFail() throws {
    let altered = try Self.replacingOnce(
      document, "| `riempimento` | 20 | 20/20 |", "| `riempimento` | 20 | 19/20 |")
    #expect(Self.unknownFieldFindings(altered, measurement).count == 1)

    var copy = measurement
    copy.unknownFields[0].survived -= 1
    let findings = Self.unknownFieldFindings(document, copy)
    #expect(findings.count == 1)
    #expect(findings.first?.contains("altro:Valore@2: «Sopravvissuto invariato»") == true)
  }

  @Test("Controllo: § Sidecar malformato rileva motivo, esito e JSON alterati")
  func malformedChecksCanFail() throws {
    let reason = "Line 5: Couldn't find end of Start Tag Description"
    let altered = try Self.replacingOnce(
      document, "- motivo: `\(reason)`", "- motivo: `Line 6: errore`")
    #expect(Self.malformedFindings(altered, measurement).count == 1)
    let rewritten = try Self.replacingOnce(document, "- riscritto: no", "- riscritto: sì")
    #expect(Self.malformedFindings(rewritten, measurement).count == 1)

    var copy = measurement
    copy.malformed[0].rewritten = true
    copy.malformed[0].unchanged = false
    let findings = Self.malformedFindings(document, copy)
    #expect(findings.contains("§ Sidecar malformato: il JSON dice rewritten = true"))
    #expect(findings.contains("§ Sidecar malformato: il JSON dice unchanged = false"))
    #expect(findings.contains { $0.contains("manca la riga a terminale") })
  }

  @Test("Controllo: § Scrittore coordinato rileva un conteggio, un'attesa e un `—` alterati")
  func coordinatedChecksCanFail() throws {
    let p2 = "| `P2-fra-controllo-e-sostituzione` | `swap` | `conserva` | 20 | 20 | 0 | 20 |"
    let count = try Self.replacingOnce(
      document, p2, p2.replacingOccurrences(of: "| 20 | 20 | 0 |", with: "| 20 | 19 | 1 |"))
    #expect(Self.coordinatedFindings(count, measurement).count == 2)

    let dash = "| `P1-prima-del-controllo` | `rename` | `conserva` | 20 | 20 | 0 | — |"
    let wait = try Self.replacingOnce(
      document, dash, dash.replacingOccurrences(of: "—", with: "20"))
    let waitFindings = Self.coordinatedFindings(wait, measurement)
    #expect(waitFindings.count == 1)
    #expect(waitFindings.first?.contains("«Attesa del coordinamento osservata»") == true)

    var copy = measurement
    let index = try #require(
      copy.interference.firstIndex {
        $0.id == "coordinata/P3-fra-sostituzione-e-verifica/rename/conserva"
      })
    copy.interference[index].reps[0].coordinationWaitObserved = false
    copy.interference[index].reps[1].finalHasWriterMark = false
    let findings = Self.coordinatedFindings(document, copy)
    #expect(findings.count == 3)
    #expect(findings.allSatisfy { $0.contains("P3-fra-sostituzione-e-verifica/rename/conserva") })
  }

  @Test("Controllo: un valore di detection fuori dalle quattro colonne è rilevato")
  func unknownDetectionIsDetected() throws {
    var copy = measurement
    let index = try #require(
      copy.interference.firstIndex { $0.mode == WriterMode.nonCoordinata.rawValue })
    copy.interference[index].reps[0].detection = "al-caso"
    let findings = Self.uncoordinatedFindings(document, copy)
    #expect(findings.contains { $0.contains("ha detection «al-caso»") })
  }

  @Test("Controllo: un JSON incoerente con la regola, un motivo o un paragrafo mancante")
  func adrChecksCanFail() throws {
    var outcome = measurement
    outcome.decision.outcome = Adr013Rule.confirmed
    let outcomeFindings = Self.adrFindings(document, outcome)
    #expect(outcomeFindings.contains { $0.contains("decision.outcome del JSON «confermato»") })
    #expect(outcomeFindings.contains { $0.contains("diverso da decision.outcome «confermato»") })

    // Con P2 rilevato anche con `rename`, la regola dà `confermato`: documento e JSON restano
    // `emendato`, e il confronto con il ricalcolo fallisce.
    var detected = measurement
    for index in detected.interference.indices
    where detected.interference[index].id.hasPrefix(
      "non-coordinata/P2-fra-controllo-e-sostituzione/rename/")
    {
      for rep in detected.interference[index].reps.indices {
        detected.interference[index].reps[rep].detection = "alla-verifica"
        detected.interference[index].reps[rep].silentLoss = false
      }
    }
    #expect(Adr013Rule.decide(detected).outcome == Adr013Rule.confirmed)
    #expect(
      Self.adrFindings(document, detected).contains {
        $0.contains("esito «emendato», atteso «confermato» da Adr013Rule.decide")
      })

    let reason = try #require(measurement.decision.reasons.last)
    let noReason = try Self.replacingOnce(document, "- \(reason)\n", "")
    #expect(
      Self.adrFindings(noReason, measurement) == [
        "§ Esito su ADR-013, motivi: manca la riga di \(reason)"
      ])

    let noParagraph = try Self.replacingOnce(
      document, "### Testo di sostituzione proposto", "### Testo proposto")
    #expect(
      Self.adrFindings(noParagraph, measurement) == [
        "§ Esito su ADR-013: esito emendato senza il paragrafo «Testo di sostituzione proposto»"
      ])

    let twoMarkers = try Self.replacingOnce(
      document, "Motivi della regola", "ADR-013: **emendato**\n\nMotivi della regola")
    #expect(
      Self.adrFindings(twoMarkers, measurement) == [
        "§ Esito su ADR-013: 2 righe «ADR-013: **…**», attesa una"
      ])
  }

  @Test("Controllo: uno strumento non nominato o una frase di imitazione sono rilevati")
  func interoperabilityChecksCanFail() throws {
    let section = try #require(
      ResultDocument.section(Self.interoperabilitySection, in: document))
    let noDigikam = try Self.replacingOnce(
      document, section, section.replacingOccurrences(of: "digiKam", with: "un altro"))
    let toolFindings = Self.interoperabilityFindings(noDigikam)
    #expect(toolFindings.contains("§ Interoperabilità non misurata: non nomina digiKam"))

    let imitating = try Self.replacingOnce(
      document, "Nessuno strumento reale è stato usato.\n",
      "Nessuno strumento reale è stato usato.\n\nLo scrittore simulato imita Lightroom.\n")
    let findings = Self.interoperabilityFindings(imitating)
    #expect(findings.count == 1)
    #expect(findings.first?.contains("«Lo scrittore simulato imita Lightroom»") == true)

    #expect(Self.imitationFindings("Il banco è un'imitazione di Bridge: utile.").count == 1)
    #expect(Self.imitationFindings("Il banco non è un'imitazione di Bridge.") == [])
    #expect(Self.imitationFindings("Limiti limitati: nessun problema. Imitano tutti.").count == 1)
  }
}
