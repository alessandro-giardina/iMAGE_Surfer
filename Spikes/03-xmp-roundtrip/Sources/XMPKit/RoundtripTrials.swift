import Foundation

// Le prove di andata e ritorno del cancello n°3, da `R01` a `R07` (AC-3…AC-9), come le descrive
// § *Prove di andata e ritorno* del piano di US-003.
//
// Ogni ripetizione lavora in `<workRoot>/<prova>/<n>/`, su una copia nuova delle sole fixture che
// le servono: le immagini e i sidecar in `immagini/`, lo stato del protocollo (copie della versione
// precedente) in `stato/`, fuori dalla cartella delle immagini. Le scritture del banco usano
// `SidecarWriter` in processo con `strategy: .rename`, salvo `R04`, che marca e toglie lo scarto
// con due processi figli `xmpbench judge` distinti. Ogni oracolo è un `Check` con atteso e
// osservato come stringhe.

/// Le prove di andata e ritorno.
public enum RoundtripTrials {
  /// Le prove, in ordine, con il criterio di accettazione che provano.
  public static let catalog: [(id: String, criterion: String)] = [
    ("R01-nome", "AC-3"),
    ("R02-stessa-radice", "AC-4"),
    ("R03-scarto-indipendente", "AC-5"),
    ("R04-etichetta-di-terzi", "AC-6"),
    ("R05-lettura-esterna", "AC-7"),
    ("R06-campi-sconosciuti", "AC-8"),
    ("R07-malformato", "AC-9"),
  ]

  /// Ripetizioni predefinite di ciascuna prova, salvo `R06`.
  public static let defaultRepetitions = 5
  /// Riscritture consecutive predefinite di `R06`.
  public static let defaultUnknownTrials = 20
  /// Scadenza dei processi figli `xmpbench judge` di `R04`, in secondi.
  public static let childTimeout: TimeInterval = 60

  /// Valore di un oracolo per una cosa assente.
  public static let absent = "assente"
  /// Valore di un oracolo per una cosa presente.
  public static let present = "presente"

  // MARK: Varianti esterne di R05

  /// Un sidecar costruito come byte da un modello che non passa dallo scrittore del banco.
  public struct ExternalLabelVariant: Sendable, Equatable {
    /// Il nome della variante, che è anche il nome del file letto.
    public let name: String
    /// Il testo completo del sidecar.
    public let text: String
    /// Vero se la lettura deve dare «da scartare».
    public let rejected: Bool
  }

  /// Testa del modello delle varianti, fino agli attributi di `rdf:Description` esclusi.
  static let variantHead =
    "<?xpacket begin=\"\u{FEFF}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>\n"
    + "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\">\n"
    + " <rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">\n"
    + "  <rdf:Description rdf:about=\"\"\n"
    + "    xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\"\n"
    + "    xmp:Rating=\"3\""
  /// Coda del modello delle varianti, dopo la chiusura di `rdf:Description`.
  static let variantTail =
    "\n </rdf:RDF>\n"
    + "</x:xmpmeta>\n"
    + "<?xpacket end=\"w\"?>"

  /// Le sette varianti di AC-7, costruite come stringhe letterali e **senza** `XMPPacket.set` né
  /// `serialized`: `Reject` attributo, `Reject` elemento, `reject`, ` Reject`, `Rifiuta`, vuoto e
  /// assente.
  public static let externalLabelVariants: [ExternalLabelVariant] = [
    ExternalLabelVariant(
      name: "reject-attributo",
      text: variantHead + "\n    xmp:Label=\"Reject\"/>" + variantTail, rejected: true),
    ExternalLabelVariant(
      name: "reject-elemento",
      text: variantHead + ">\n   <xmp:Label>Reject</xmp:Label>\n  </rdf:Description>"
        + variantTail,
      rejected: true),
    ExternalLabelVariant(
      name: "minuscolo",
      text: variantHead + "\n    xmp:Label=\"reject\"/>" + variantTail, rejected: false),
    ExternalLabelVariant(
      name: "spazio-iniziale",
      text: variantHead + "\n    xmp:Label=\" Reject\"/>" + variantTail, rejected: false),
    ExternalLabelVariant(
      name: "rifiuta",
      text: variantHead + "\n    xmp:Label=\"Rifiuta\"/>" + variantTail, rejected: false),
    ExternalLabelVariant(
      name: "vuoto",
      text: variantHead + "\n    xmp:Label=\"\"/>" + variantTail, rejected: false),
    ExternalLabelVariant(
      name: "assente",
      text: variantHead + "/>" + variantTail, rejected: false),
  ]

  // MARK: Esecuzione

  /// Esegue le prove da `R01` a `R07` e stampa una riga per evento: `PROVA` per ogni ripetizione,
  /// `CAMPO` per ogni campo sconosciuto e `MALFORMATO` per il sidecar malformato.
  ///
  /// - Parameters:
  ///   - repetitions: le ripetizioni di ciascuna prova salvo `R06`.
  ///   - unknownTrials: le riscritture consecutive del rating di `R06`, eseguite una volta.
  ///   - workRoot: la radice dell'area di lavoro; ogni ripetizione in `<workRoot>/<prova>/<n>/`.
  ///   - fixtures: le fixture versionate, con il loro `MANIFEST.json`.
  ///   - xmpbench: l'eseguibile dei processi figli di `R04`.
  ///   - print: la stampa di una riga.
  /// - Returns: le sette prove, i campi sconosciuti ordinati per chiave e l'esito sul sidecar
  ///   malformato, aggregato sulle ripetizioni di `R07`.
  /// - Throws: un errore del banco (copia delle fixture, lettura, avvio di un processo figlio): mai
  ///   un esito.
  public static func run(
    repetitions: Int, unknownTrials: Int, workRoot: URL, fixtures: URL = XMPPaths.fixtures,
    xmpbench: URL = XMPPaths.xmpbenchExecutable, print: (String) -> Void = { Swift.print($0) }
  ) throws -> ([RoundtripTrial], [UnknownFieldResult], MalformedResult) {
    let context = try Context(workRoot: workRoot, fixtures: fixtures, xmpbench: xmpbench)
    var trials: [RoundtripTrial] = []

    func repeated(_ index: Int, _ body: (URL) throws -> RoundtripRep) throws {
      let (id, criterion) = catalog[index]
      var reps: [RoundtripRep] = []
      for n in 1...max(repetitions, 1) {
        var rep = try body(context.repetitionDirectory(id, n))
        rep.rep = n
        print(TerminalLine.trial(id: id, rep: rep))
        reps.append(rep)
      }
      trials.append(RoundtripTrial(id: id, criterion: criterion, reps: reps))
    }

    try repeated(0, context.nameTrial)
    try repeated(1, context.sameRootTrial)
    try repeated(2, context.rejectTrial)
    try repeated(3, context.thirdPartyLabelTrial)
    try repeated(4, context.externalReadTrial)

    let (firstUnknownRep, unknownFields) = try context.unknownFieldsTrial(
      context.repetitionDirectory(catalog[5].id, 1), trials: max(unknownTrials, 1))
    var unknownRep = firstUnknownRep
    unknownRep.rep = 1
    print(TerminalLine.trial(id: catalog[5].id, rep: unknownRep))
    for field in unknownFields { print(TerminalLine.field(field)) }
    trials.append(
      RoundtripTrial(id: catalog[5].id, criterion: catalog[5].criterion, reps: [unknownRep]))

    var malformedReps: [(rep: RoundtripRep, result: MalformedResult)] = []
    try repeated(6) { directory in
      let outcome = try context.malformedTrial(directory)
      malformedReps.append(outcome)
      return outcome.rep
    }
    let malformed = MalformedResult(
      file: Fixtures.rottoSidecar,
      reason: malformedReps.first?.result.reason ?? "",
      rewritten: malformedReps.contains { $0.result.rewritten },
      unchanged: malformedReps.allSatisfy { $0.result.unchanged },
      leftovers: Array(Set(malformedReps.flatMap { $0.result.leftovers })).sorted())
    print(TerminalLine.malformed(malformed))

    return (trials, unknownFields, malformed)
  }

  /// Un oracolo: riuscito se osservato e atteso coincidono.
  static func check(_ name: String, expected: String, observed: String) -> Check {
    Check(name: name, expected: expected, observed: observed, ok: expected == observed)
  }

  /// Una ripetizione con i suoi oracoli: riuscita se lo sono tutti.
  static func rep(_ checks: [Check], pids: [Int32] = []) -> RoundtripRep {
    RoundtripRep(rep: 0, ok: checks.allSatisfy(\.ok), checks: checks, pids: pids)
  }

  // MARK: - Contesto

  /// Le fixture, il manifest e gli strumenti condivisi dalle prove.
  struct Context {
    let workRoot: URL
    let fixtures: URL
    let xmpbench: URL
    /// SHA-256 di ogni fixture, dal manifest.
    let manifest: [String: String]

    init(workRoot: URL, fixtures: URL, xmpbench: URL) throws {
      self.workRoot = workRoot
      self.fixtures = fixtures
      self.xmpbench = xmpbench
      let manifest = try JSONDecoder().decode(
        FixtureManifest.self,
        from: Data(
          contentsOf: fixtures.appending(
            path: Fixtures.manifestFileName, directoryHint: .notDirectory)))
      self.manifest = Dictionary(
        manifest.files.map { ($0.path, $0.sha256) }, uniquingKeysWith: { first, _ in first })
    }

    /// `<workRoot>/<id>/<n>/`.
    func repetitionDirectory(_ id: String, _ n: Int) -> URL {
      workRoot.appending(path: "\(id)/\(n)", directoryHint: .isDirectory)
    }

    /// Copia le fixture `names` in `<directory>/immagini/` e restituisce quella cartella.
    func images(_ names: [String], in directory: URL) throws -> URL {
      let folder = directory.appending(path: "immagini", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      for name in names {
        try FileManager.default.copyItem(
          at: fixtures.appending(path: name, directoryHint: .notDirectory),
          to: folder.appending(path: name, directoryHint: .notDirectory))
      }
      return folder
    }

    /// `<directory>/stato/`, lo stato del protocollo fuori dalla cartella delle immagini.
    func stateDirectory(_ directory: URL) -> URL {
      directory.appending(path: "stato", directoryHint: .isDirectory)
    }

    /// Una scrittura del banco in processo, con `rename`; la versione nota è il sidecar su disco.
    func write(_ change: JudgmentChange, _ image: URL, state: URL) throws -> WriteRecord {
      let sidecar = SidecarNaming.sidecarURL(for: image)
      let known = try data(sidecar).map(Fixtures.sha256Hex(of:))
      return SidecarWriter.write(
        change: change, image: image, knownDigest: known, strategy: .rename,
        stateDirectory: state)
    }

    /// I byte di `url`, oppure `nil` se non esiste.
    func data(_ url: URL) throws -> Data? {
      guard FileManager.default.fileExists(atPath: url.fileSystemPath) else { return nil }
      return try Data(contentsOf: url)
    }

    /// `presente` o `assente`.
    func presence(_ url: URL) -> String {
      FileManager.default.fileExists(atPath: url.fileSystemPath) ? present : absent
    }

    /// SHA-256 del file, oppure `assente`.
    func digest(_ url: URL) throws -> String {
      try data(url).map(Fixtures.sha256Hex(of:)) ?? absent
    }

    /// SHA-256 del manifest per la fixture `name`.
    func manifestDigest(_ name: String) -> String {
      manifest[name] ?? absent
    }

    /// Il giudizio del sidecar di `image`; `nil` se il sidecar non esiste.
    ///
    /// - Throws: `XMPParseError` se il sidecar è malformato.
    func judgment(_ image: URL) throws -> Judgment? {
      guard let bytes = try data(SidecarNaming.sidecarURL(for: image)) else { return nil }
      return Judgment.read(try XMPPacket(data: bytes))
    }

    /// Il rating del sidecar di `image` come testo, oppure `assente`.
    func ratingText(_ judgment: Judgment?) -> String {
      judgment?.rating.map(String.init) ?? absent
    }

    // MARK: R01-nome (AC-3)

    /// Rating 3 su `foto.jpg`: esiste `foto.jpg.xmp`, non esiste `foto.xmp`, `foto.jpg` è
    /// invariata, la rilettura dà 3.
    func nameTrial(_ directory: URL) throws -> RoundtripRep {
      let folder = try images([Fixtures.fotoJPEG], in: directory)
      let image = folder.appending(path: Fixtures.fotoJPEG, directoryHint: .notDirectory)
      let record = try write(.setRating(3), image, state: stateDirectory(directory))
      return RoundtripTrials.rep([
        check(
          "esito-scrittura", expected: WriteOutcome.written.rawValue,
          observed: record.outcome.rawValue),
        check(
          "foto.jpg.xmp", expected: present,
          observed: presence(SidecarNaming.sidecarURL(for: image))),
        check(
          "foto.xmp", expected: absent,
          observed: presence(SidecarNaming.legacyRootURL(for: image))),
        check(
          "foto.jpg-sha256", expected: manifestDigest(Fixtures.fotoJPEG),
          observed: try digest(image)),
        check("rilettura-rating", expected: "3", observed: ratingText(try judgment(image))),
      ])
    }

    // MARK: R02-stessa-radice (AC-4)

    /// Rating 2 su `foto.jpg` e 4 su `foto.heic`: due sidecar con digest diversi, rilettura 2 e 4,
    /// nessun `foto.xmp`, immagini invariate.
    func sameRootTrial(_ directory: URL) throws -> RoundtripRep {
      let folder = try images([Fixtures.fotoJPEG, Fixtures.fotoHEIC], in: directory)
      let jpeg = folder.appending(path: Fixtures.fotoJPEG, directoryHint: .notDirectory)
      let heic = folder.appending(path: Fixtures.fotoHEIC, directoryHint: .notDirectory)
      let state = stateDirectory(directory)
      let jpegRecord = try write(.setRating(2), jpeg, state: state)
      let heicRecord = try write(.setRating(4), heic, state: state)
      let jpegSidecar = SidecarNaming.sidecarURL(for: jpeg)
      let heicSidecar = SidecarNaming.sidecarURL(for: heic)
      let jpegDigest = try digest(jpegSidecar)
      let heicDigest = try digest(heicSidecar)
      return RoundtripTrials.rep([
        check(
          "esito-jpg", expected: WriteOutcome.written.rawValue,
          observed: jpegRecord.outcome.rawValue),
        check(
          "esito-heic", expected: WriteOutcome.written.rawValue,
          observed: heicRecord.outcome.rawValue),
        check("foto.jpg.xmp", expected: present, observed: presence(jpegSidecar)),
        check("foto.heic.xmp", expected: present, observed: presence(heicSidecar)),
        check(
          "digest-diversi", expected: "si",
          observed: TerminalLine.yesNo(
            jpegDigest != heicDigest && jpegDigest != absent && heicDigest != absent)),
        check("rilettura-jpg", expected: "2", observed: ratingText(try judgment(jpeg))),
        check("rilettura-heic", expected: "4", observed: ratingText(try judgment(heic))),
        check(
          "foto.xmp", expected: absent,
          observed: presence(SidecarNaming.legacyRootURL(for: jpeg))),
        check(
          "foto.jpg-sha256", expected: manifestDigest(Fixtures.fotoJPEG),
          observed: try digest(jpeg)),
        check(
          "foto.heic-sha256", expected: manifestDigest(Fixtures.fotoHEIC),
          observed: try digest(heic)),
      ])
    }

    // MARK: R03-scarto-indipendente (AC-5)

    /// Rating 1, poi scarto: `Label=Reject`, `Rating=1`; tolto lo scarto: `Label` assente,
    /// `Rating=1`.
    func rejectTrial(_ directory: URL) throws -> RoundtripRep {
      let folder = try images([Fixtures.fotoJPEG], in: directory)
      let image = folder.appending(path: Fixtures.fotoJPEG, directoryHint: .notDirectory)
      let state = stateDirectory(directory)
      let rated = try write(.setRating(1), image, state: state)
      let marked = try write(.markReject, image, state: state)
      let afterMark = try judgment(image)
      let unmarked = try write(.unmarkReject, image, state: state)
      let afterUnmark = try judgment(image)
      let written = WriteOutcome.written.rawValue
      return RoundtripTrials.rep([
        check("esito-rating", expected: written, observed: rated.outcome.rawValue),
        check("esito-scarto", expected: written, observed: marked.outcome.rawValue),
        check(
          "dopo-scarto-label", expected: Judgment.rejectLabel,
          observed: afterMark?.label ?? absent),
        check("dopo-scarto-rating", expected: "1", observed: ratingText(afterMark)),
        check("esito-rimozione", expected: written, observed: unmarked.outcome.rawValue),
        check("dopo-rimozione-label", expected: absent, observed: afterUnmark?.label ?? absent),
        check("dopo-rimozione-rating", expected: "1", observed: ratingText(afterUnmark)),
      ])
    }

    // MARK: R04-etichetta-di-terzi (AC-6)

    /// Su `rosso.jpg` lo scarto è un processo figlio `xmpbench judge --reject on`, che termina; la
    /// rimozione è un secondo processo figlio `--reject off`, con un pid diverso. Dopo il primo:
    /// `Label=Reject`, `LabelBeforeReject=Red`. Dopo il secondo: `Label=Red`, campo privato
    /// assente, `Rating=2`.
    func thirdPartyLabelTrial(_ directory: URL) throws -> RoundtripRep {
      let folder = try images([Fixtures.rossoImage, Fixtures.rossoSidecar], in: directory)
      let image = folder.appending(path: Fixtures.rossoImage, directoryHint: .notDirectory)
      let state = stateDirectory(directory)

      func judge(_ value: String) throws -> (pid: Int32, status: String) {
        let child = try RunningProcess.launch(
          xmpbench.fileSystemPath,
          [
            "judge", "--image", image.fileSystemPath, "--reject", value, "--state-dir",
            state.fileSystemPath,
          ])
        let result = child.wait(timeout: RoundtripTrials.childTimeout)
        let status =
          result.timedOut
          ? "scadenza" : result.exitedNormally ? String(result.status) : "segnale-\(result.status)"
        return (child.pid, status)
      }

      let first = try judge("on")
      let afterMark = try judgment(image)
      let second = try judge("off")
      let afterUnmark = try judgment(image)
      return RoundtripTrials.rep(
        [
          check("stato-scarto", expected: "0", observed: first.status),
          check(
            "dopo-scarto-label", expected: Judgment.rejectLabel,
            observed: afterMark?.label ?? absent),
          check(
            "dopo-scarto-etichetta-precedente", expected: "Red",
            observed: afterMark?.labelBeforeReject ?? absent),
          check("stato-rimozione", expected: "0", observed: second.status),
          check(
            "pid-diversi", expected: "si", observed: TerminalLine.yesNo(first.pid != second.pid)),
          check("dopo-rimozione-label", expected: "Red", observed: afterUnmark?.label ?? absent),
          check(
            "dopo-rimozione-etichetta-precedente", expected: absent,
            observed: afterUnmark?.labelBeforeReject ?? absent),
          check("dopo-rimozione-rating", expected: "2", observed: ratingText(afterUnmark)),
        ], pids: [first.pid, second.pid])
    }

    // MARK: R05-lettura-esterna (AC-7)

    /// Lettura di `estraneo.jpg.xmp` (scartata), di `rosso.jpg.xmp` (non scartata) e delle sette
    /// varianti di `externalLabelVariants`, scritte come byte in `<directory>/varianti/`.
    func externalReadTrial(_ directory: URL) throws -> RoundtripRep {
      let folder = try images(
        [
          Fixtures.estraneoImage, Fixtures.estraneoSidecar, Fixtures.rossoImage,
          Fixtures.rossoSidecar,
        ], in: directory)
      func verdict(_ judgment: Judgment?) -> String {
        judgment?.rejected == true ? "scartata" : "non-scartata"
      }
      var checks: [Check] = [
        check(
          Fixtures.estraneoSidecar, expected: "scartata",
          observed: verdict(
            try judgment(
              folder.appending(path: Fixtures.estraneoImage, directoryHint: .notDirectory)))),
        check(
          Fixtures.rossoSidecar, expected: "non-scartata",
          observed: verdict(
            try judgment(
              folder.appending(path: Fixtures.rossoImage, directoryHint: .notDirectory)))),
      ]
      let variants = directory.appending(path: "varianti", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: variants, withIntermediateDirectories: true)
      for variant in RoundtripTrials.externalLabelVariants {
        let file = variants.appending(path: "\(variant.name).xmp", directoryHint: .notDirectory)
        try Data(variant.text.utf8).write(to: file, options: .withoutOverwriting)
        let packet = try XMPPacket(data: Data(contentsOf: file))
        checks.append(
          check(
            variant.name, expected: variant.rejected ? "scartata" : "non-scartata",
            observed: verdict(Judgment.read(packet))))
      }
      return RoundtripTrials.rep(checks)
    }

    // MARK: R06-campi-sconosciuti (AC-8)

    /// `trials` riscritture consecutive del rating, `(i % 5) + 1`, su `ignoti.jpg.xmp`. Dopo
    /// ognuna, per ogni chiave dell'inventario originale, il campo è sopravvissuto se il valore
    /// coincide; una chiave sparita conta come non sopravvissuta.
    func unknownFieldsTrial(
      _ directory: URL, trials: Int
    ) throws -> (RoundtripRep, [UnknownFieldResult]) {
      let folder = try images([Fixtures.ignotiImage, Fixtures.ignotiSidecar], in: directory)
      let image = folder.appending(path: Fixtures.ignotiImage, directoryHint: .notDirectory)
      let sidecar = SidecarNaming.sidecarURL(for: image)
      let state = stateDirectory(directory)
      let original = try UnknownFields.inventory(Data(contentsOf: sidecar))
      var survived = Dictionary(uniqueKeysWithValues: original.keys.map { ($0, 0) })
      var written = 0
      var reread = 0
      for i in 0..<trials {
        let rating = (i % 5) + 1
        let record = try write(.setRating(rating), image, state: state)
        if record.outcome == .written { written += 1 }
        if try judgment(image)?.rating == rating { reread += 1 }
        let current = try UnknownFields.inventory(Data(contentsOf: sidecar))
        for (key, value) in original where current[key] == value {
          survived[key, default: 0] += 1
        }
      }
      let results = original.keys.sorted().map { key in
        UnknownFieldResult(field: key, trials: trials, survived: survived[key] ?? 0)
      }
      var checks = [
        check("scritture", expected: "\(trials)/\(trials)", observed: "\(written)/\(trials)"),
        check("riletture", expected: "\(trials)/\(trials)", observed: "\(reread)/\(trials)"),
      ]
      for result in results {
        checks.append(
          check(
            result.field, expected: "\(trials)/\(trials)",
            observed: "\(result.survived)/\(trials)"))
      }
      return (RoundtripTrials.rep(checks), results)
    }

    // MARK: R07-malformato (AC-9)

    /// Rating 3 su `rotto.jpg`: esito `malformato` con il motivo, `rotto.jpg.xmp` con lo SHA-256
    /// del manifest, nessun temporaneo né copia nella cartella né nello stato, `rotto.jpg`
    /// invariato.
    func malformedTrial(_ directory: URL) throws -> (rep: RoundtripRep, result: MalformedResult) {
      let folder = try images([Fixtures.rottoImage, Fixtures.rottoSidecar], in: directory)
      let image = folder.appending(path: Fixtures.rottoImage, directoryHint: .notDirectory)
      let sidecar = SidecarNaming.sidecarURL(for: image)
      let state = stateDirectory(directory)
      let record = try write(.setRating(3), image, state: state)
      let sidecarDigest = try digest(sidecar)
      let unchanged = sidecarDigest == manifestDigest(Fixtures.rottoSidecar)
      let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.fileSystemPath)
        .filter { $0 != Fixtures.rottoImage && $0 != Fixtures.rottoSidecar }.sorted()
      let backups = presence(
        state.appending(path: SidecarWriter.backupDirectoryName, directoryHint: .isDirectory))
      let reason = record.reason ?? ""
      let rep = RoundtripTrials.rep([
        check(
          "esito-scrittura", expected: WriteOutcome.malformed.rawValue,
          observed: record.outcome.rawValue),
        check("motivo", expected: "presente", observed: reason.isEmpty ? absent : present),
        check(
          "rotto.jpg.xmp-sha256", expected: manifestDigest(Fixtures.rottoSidecar),
          observed: sidecarDigest),
        check(
          "rotto.jpg-sha256", expected: manifestDigest(Fixtures.rottoImage),
          observed: try digest(image)),
        check(
          "residui", expected: "nessuno",
          observed: leftovers.isEmpty ? "nessuno" : leftovers.joined(separator: ",")),
        check("copia-precedente", expected: absent, observed: backups),
      ])
      return (
        rep,
        MalformedResult(
          file: Fixtures.rottoSidecar, reason: reason,
          rewritten: record.writtenDigest != nil || !unchanged, unchanged: unchanged,
          leftovers: leftovers)
      )
    }
  }
}
