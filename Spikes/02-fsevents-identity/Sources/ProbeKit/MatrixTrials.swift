import Foundation

/// Le prove della matrice di FR-054 (AC-6), una per riga, con le due varianti delle righe 4 e 8.
public enum MatrixTrialKind: String, Sendable, Equatable, CaseIterable {
  case m01 = "M01-app-rename-move"
  case m02 = "M02-ext-rename-pair"
  case m03 = "M03-ext-move-pair"
  case m04a = "M04a-ext-safe-save-cocoa"
  case m04b = "M04b-ext-safe-save-posix"
  case m05 = "M05-ext-copy-pair"
  case m06 = "M06-ext-move-image-alone"
  case m07 = "M07-ext-move-image-cross-volume"
  case m08a = "M08a-ext-modify-in-place"
  case m08b = "M08b-ext-modify-atomic"
  case m09 = "M09-ext-move-between-indexed"
  case m10 = "M10-ext-orphan-sidecar"

  /// La riga di FR-054.
  public var row: Int {
    switch self {
    case .m01: 1
    case .m02: 2
    case .m03: 3
    case .m04a, .m04b: 4
    case .m05: 5
    case .m06: 6
    case .m07: 7
    case .m08a, .m08b: 8
    case .m09: 9
    case .m10: 10
    }
  }

  /// Vero se la prova usa la classe di destinazione.
  public var usesCrossVolumeTarget: Bool { self == .m07 || self == .m10 }

  /// Vero se il sidecar si rimuove prima dell'operazione.
  public var removesSidecarFirst: Bool { self == .m08a || self == .m08b }
}

/// Le prove della matrice di FR-054. M01 agisce dal processo del banco; tutte le altre da un
/// **processo figlio reale**, `fsbench external-op`, che fa le veci di un'altra applicazione.
public enum MatrixTrials {
  /// Il nome di base della coppia nelle prove: `IMG.jpg` e `IMG.xmp`.
  static let stem = "IMG"
  /// Il nome di base dopo la rinomina (M01, M02).
  static let renamedStem = "IMG-r"

  /// Esegue le prove sulla classe, `repetitions` volte ciascuna, e stampa una riga `PROVA` per
  /// ripetizione con le primitive, `sidecarAccanto` e, per M05, `copiaDistinta`.
  ///
  /// Ogni ripetizione lavora in `matrix/<prova>-<n>/`, con la coppia della fixture e `UF_TRACKED`
  /// sull'immagine; M07 e M10 portano l'immagine in `<destinazione>/matrix-in/<prova>-<n>/`. Dopo
  /// l'operazione le primitive si valutano sulla posizione attesa dell'immagine. Le directory della
  /// ripetizione si rimuovono, sotto le sole radici di prova.
  ///
  /// - Parameters:
  ///   - trials: un sottoinsieme delle prove, per i test.
  ///   - executable: il binario `fsbench` eseguito come processo figlio.
  ///   - print: riceve ogni riga `PROVA`.
  /// - Throws: `TrialError` se la classe non è configurata o la guardia rifiuta;
  ///   `ExternalOpError` se un processo figlio fallisce; l'errore di un passo del banco.
  public static func run(
    volumeClass: VolumeClass, config: VolumeConfig, repetitions: Int,
    trials: [MatrixTrialKind] = MatrixTrialKind.allCases,
    allowVirtual: Bool = VolumeGuard.allowVirtualFromEnvironment,
    executable: String = ExternalOp.currentExecutable,
    print: (String) -> Void
  ) throws -> [MatrixTrial] {
    let classConfig = try TrialSupport.verifiedConfig(
      volumeClass, config: config, allowVirtual: allowVirtual)
    let target = CrossVolumeTarget.resolve(
      for: volumeClass, config: config, allowVirtual: allowVirtual)
    let roots = [classConfig.rootURL] + (target.rootURL.map { [$0] } ?? [])

    var results: [MatrixTrial] = []
    for kind in trials {
      var reps: [MatrixRep] = []
      for rep in 1...max(repetitions, 1) {
        let result = try runOne(
          kind, rep: rep, root: classConfig.rootURL, target: target, roots: roots,
          executable: executable)
        reps.append(result)
        var fields = Primitive.allCases.map {
          ($0.rawValue, result.primitives[$0.rawValue]?.rawValue ?? TerminalLine.missing)
        }
        fields.append(("sidecarAccanto", TerminalLine.yesNo(result.sidecarAccanto)))
        if let distinct = result.distinctFromOriginal {
          fields.append(("copiaDistinta", TerminalLine.yesNo(distinct)))
        }
        print(
          TerminalLine.prova(
            volumeClass: volumeClass.rawValue, trial: kind.rawValue, rep: rep, fields: fields))
      }
      results.append(
        MatrixTrial(
          volumeClass: volumeClass.rawValue, row: kind.row, trialId: kind.rawValue, reps: reps))
    }
    return results
  }

  /// Una ripetizione di una prova.
  static func runOne(
    _ kind: MatrixTrialKind, rep: Int, root: URL, target: CrossVolumeTarget, roots: [URL],
    executable: String
  ) throws -> MatrixRep {
    let trialName = "\(kind.rawValue)-\(rep)"
    var targetDirectory: URL?
    if kind.usesCrossVolumeTarget {
      guard let targetRoot = target.rootURL else {
        let reason = IdentityTrials.unavailableReason(target)
        return MatrixRep(
          rep: rep,
          primitives: Dictionary(
            uniqueKeysWithValues: Primitive.allCases.map { ($0.rawValue, .nonApplicabile) }),
          sidecarAccanto: false,
          reasons: Dictionary(
            uniqueKeysWithValues: Primitive.allCases.map { ($0.rawValue, reason) }))
      }
      targetDirectory = targetRoot.appending(
        path: "matrix-in/\(trialName)", directoryHint: .isDirectory)
    }
    let directory = root.appending(path: "matrix/\(trialName)", directoryHint: .isDirectory)
    let cleanup = [directory] + (targetDirectory.map { [$0] } ?? [])
    try TrialSupport.remove(cleanup, within: roots)
    defer { try? TrialSupport.remove(cleanup, within: roots) }

    let base =
      kind == .m09
      ? directory.appending(path: "indicizzata-a", directoryHint: .isDirectory) : directory
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    let image = file(stem, in: base, extension: Fixtures.imageExtension)
    let sidecar = file(stem, in: base, extension: Fixtures.sidecarExtension)
    try IdentitySample.prepareTrackedCopy(from: TrialSupport.fixtureImage, to: image)
    try FileManager.default.copyItem(at: TrialSupport.fixtureSidecar, to: sidecar)
    if kind.removesSidecarFirst { try FileManager.default.removeItem(at: sidecar) }

    let before = IdentitySample.capture(image)
    let bookmark = try? IdentitySample.bookmark(for: image)
    let expected = try perform(
      kind, image: image, sidecar: sidecar, directory: directory,
      targetDirectory: targetDirectory, executable: executable)

    let verdicts = TrialSupport.evaluateAll(
      before: before, expected: expected, bookmark: bookmark)
    var primitives: [String: Outcome] = [:]
    var reasons: [String: String] = [:]
    for (primitive, verdict) in verdicts {
      primitives[primitive.rawValue] = verdict.outcome
      if let reason = verdict.reason { reasons[primitive.rawValue] = reason }
    }
    let expectedSidecar = expected.deletingPathExtension().appendingPathExtension(
      Fixtures.sidecarExtension)
    var distinct: Bool?
    if kind == .m05 {
      distinct = distinctFromOriginal(original: before, copy: IdentitySample.capture(expected))
    }
    return MatrixRep(
      rep: rep, primitives: primitives,
      sidecarAccanto: FileManager.default.fileExists(atPath: expectedSidecar.fileSystemPath),
      distinctFromOriginal: distinct, reasons: reasons.isEmpty ? nil : reasons)
  }

  /// Esegue l'operazione della prova e restituisce la posizione attesa dell'immagine.
  static func perform(
    _ kind: MatrixTrialKind, image: URL, sidecar: URL, directory: URL, targetDirectory: URL?,
    executable: String
  ) throws -> URL {
    func external(_ op: ExternalOp, _ urls: URL...) throws {
      try op.invoke(urls.map(\.fileSystemPath), executable: executable)
    }
    func subdirectory(_ name: String) throws -> URL {
      let url = directory.appending(path: name, directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      return url
    }
    switch kind {
    case .m01:
      let renamedImage = file(renamedStem, in: directory, extension: Fixtures.imageExtension)
      let renamedSidecar = file(renamedStem, in: directory, extension: Fixtures.sidecarExtension)
      try FileManager.default.moveItem(at: image, to: renamedImage)
      try FileManager.default.moveItem(at: sidecar, to: renamedSidecar)
      let other = try subdirectory("altra")
      let movedImage = other.appending(path: renamedImage.lastPathComponent)
      try FileManager.default.moveItem(at: renamedImage, to: movedImage)
      try FileManager.default.moveItem(
        at: renamedSidecar, to: other.appending(path: renamedSidecar.lastPathComponent))
      return movedImage
    case .m02:
      let renamedImage = file(renamedStem, in: directory, extension: Fixtures.imageExtension)
      try external(.rename, image, renamedImage)
      try external(
        .rename, sidecar, file(renamedStem, in: directory, extension: Fixtures.sidecarExtension))
      return renamedImage
    case .m03:
      let other = try subdirectory("altra")
      let movedImage = other.appending(path: image.lastPathComponent)
      try external(.move, image, movedImage)
      try external(.move, sidecar, other.appending(path: sidecar.lastPathComponent))
      return movedImage
    case .m04a, .m08b:
      try external(.safeSaveCocoa, image)
      return image
    case .m04b:
      try external(.safeSavePosix, image)
      return image
    case .m05:
      let copies = try subdirectory("copia")
      let copiedImage = copies.appending(path: image.lastPathComponent)
      try external(.copy, image, copiedImage)
      try external(.copy, sidecar, copies.appending(path: sidecar.lastPathComponent))
      return copiedImage
    case .m06:
      let movedImage = try subdirectory("altra").appending(path: image.lastPathComponent)
      try external(.move, image, movedImage)
      return movedImage
    case .m07, .m10:
      guard let targetDirectory else { throw TrialError.outsideRoots(image.fileSystemPath) }
      try FileManager.default.createDirectory(
        at: targetDirectory, withIntermediateDirectories: true)
      let movedImage = targetDirectory.appending(path: image.lastPathComponent)
      try external(.moveCross, image, movedImage)
      return movedImage
    case .m08a:
      try external(.modifyInPlace, image)
      return image
    case .m09:
      let movedImage = try subdirectory("indicizzata-b").appending(path: image.lastPathComponent)
      try external(.move, image, movedImage)
      return movedImage
    }
  }

  /// Per M05: vero se l'identificatore di file, di documento e di risorsa della copia sono
  /// ciascuno nullo oppure diverso da quello dell'originale.
  public static func distinctFromOriginal(original: IdentitySample, copy: IdentitySample) -> Bool {
    let fileDistinct = copy.fileId == nil || copy.fileId != original.fileId
    let documentDistinct = copy.documentId == nil || copy.documentId != original.documentId
    let resourceDistinct: Bool
    if let copyResource = copy.resourceId, let originalResource = original.resourceId {
      resourceDistinct = !copyResource.isEqual(originalResource)
    } else {
      resourceDistinct = true
    }
    return fileDistinct && documentDistinct && resourceDistinct
  }

  static func file(_ stem: String, in directory: URL, extension pathExtension: String) -> URL {
    directory.appending(path: "\(stem).\(pathExtension)", directoryHint: .notDirectory)
  }
}
