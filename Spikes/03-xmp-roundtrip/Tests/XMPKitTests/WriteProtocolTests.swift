import Foundation
import Testing

@testable import XMPKit

/// Una cartella di lavoro con una copia nuova delle fixture e una directory di stato separata,
/// fuori dalla cartella delle immagini. Si rimuove con `remove()`.
private struct Workspace {
  let folder: URL
  let state: URL

  init() throws {
    folder = try fixtureCopy()
    state = FileManager.default.temporaryDirectory
      .appending(path: "spike03-stato-\(UUID().uuidString)", directoryHint: .isDirectory)
  }

  func remove() {
    try? FileManager.default.removeItem(at: folder)
    try? FileManager.default.removeItem(at: state)
  }

  func image(_ name: String) -> URL {
    folder.appending(path: name, directoryHint: .notDirectory)
  }

  func sidecar(_ imageName: String) -> URL {
    SidecarNaming.sidecarURL(for: image(imageName))
  }

  /// Lo SHA-256 del sidecar di `imageName` come il chiamante lo legge prima di decidere; `nil` se
  /// non esiste.
  func knownDigest(_ imageName: String) throws -> String? {
    let url = sidecar(imageName)
    guard FileManager.default.fileExists(atPath: url.fileSystemPath) else { return nil }
    return try Fixtures.sha256Hex(ofFileAt: url)
  }

  /// I file di `stato/<name>/`; vuoto se la directory non esiste.
  func stateFiles(_ name: String) throws -> [URL] {
    let directory = state.appending(path: name, directoryHint: .isDirectory)
    guard FileManager.default.fileExists(atPath: directory.fileSystemPath) else { return [] }
    return try FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil)
  }

  /// I file temporanei del protocollo rimasti nella cartella delle immagini.
  func temporaryLeftovers() throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.fileSystemPath)
      .filter { $0.contains(".tmp-") }
  }

  /// Esegue il protocollo sul sidecar di `imageName`, con la versione nota letta subito prima.
  func write(
    _ change: JudgmentChange, _ imageName: String, strategy: ReplaceStrategy,
    hooks: WriteHooks = .none
  ) throws -> WriteRecord {
    SidecarWriter.write(
      change: change, image: image(imageName), knownDigest: try knownDigest(imageName),
      strategy: strategy, stateDirectory: state, hooks: hooks)
  }
}

/// Un intruso in processo, non coordinato: sostituisce il sidecar con temporaneo e `rename(2)`.
private enum Intruder {
  /// Aggiunge `simw:Mark` al sidecar corrente, conservando il resto, e restituisce i byte scritti.
  static func addMark(_ mark: String, to sidecar: URL) throws -> Data {
    var packet = try XMPPacket(data: Data(contentsOf: sidecar))
    packet.set("Mark", namespace: XMPNamespace.simw, value: mark)
    return try replace(sidecar, with: packet.serialized())
  }

  /// Imposta `xmp:Rating` nel sidecar corrente e restituisce i byte scritti.
  static func setRating(_ rating: Int, in sidecar: URL) throws -> Data {
    var packet = try XMPPacket(data: Data(contentsOf: sidecar))
    packet.set(Judgment.ratingProperty, namespace: XMPNamespace.xmp, value: String(rating))
    return try replace(sidecar, with: packet.serialized())
  }

  private static func replace(_ sidecar: URL, with data: Data) throws -> Data {
    let temporary = sidecar.deletingLastPathComponent()
      .appending(path: ".intruso-\(UUID().uuidString)", directoryHint: .notDirectory)
    try data.write(to: temporary)
    guard rename(temporary.fileSystemPath, sidecar.fileSystemPath) == 0 else {
      throw CocoaError(.fileWriteUnknown)
    }
    return data
  }
}

/// Il marchio dell'intruso nel sidecar, se c'è.
private func mark(in sidecar: URL) throws -> String? {
  try XMPPacket(data: Data(contentsOf: sidecar)).value("Mark", namespace: XMPNamespace.simw)
}

/// Il giudizio riletto dal sidecar.
private func judgment(in sidecar: URL) throws -> Judgment {
  Judgment.read(try XMPPacket(data: Data(contentsOf: sidecar)))
}

/// Gli SHA-256 di `fixtures/MANIFEST.json`, per percorso.
private func manifestDigests() throws -> [String: String] {
  let manifest = try JSONDecoder().decode(
    FixtureManifest.self,
    from: Data(
      contentsOf: XMPPaths.fixtures.appending(
        path: Fixtures.manifestFileName, directoryHint: .notDirectory)))
  return Dictionary(uniqueKeysWithValues: manifest.files.map { ($0.path, $0.sha256) })
}

@Suite("Protocollo di scrittura coordinato del sidecar (AC-3, AC-4, AC-9, AC-11)")
struct WriteProtocolTests {
  private static let intrudedImage = Fixtures.ignotiImage
  private static let benchRating = 4

  // MARK: Senza intrusi

  @Test(
    "senza intrusi l'esito è scritto, su disco c'è il digest scritto e la copia è eliminata",
    arguments: ReplaceStrategy.allCases, [Fixtures.fotoJPEG, Fixtures.ignotiImage])
  func cleanWrite(strategy: ReplaceStrategy, imageName: String) throws {
    let workspace = try Workspace()
    defer { workspace.remove() }
    let existed = try workspace.knownDigest(imageName) != nil
    var reached: [WritePoint] = []

    let record = try workspace.write(
      .setRating(3), imageName, strategy: strategy, hooks: WriteHooks { reached.append($0) })

    let sidecar = workspace.sidecar(imageName)
    #expect(record.outcome == .written)
    #expect(record.reason == nil)
    #expect(record.strategy == strategy)
    #expect(record.writeId.wholeMatch(of: /[0-9a-f]{8}/) != nil)
    #expect(reached == WritePoint.allCases)
    #expect(try Fixtures.sha256Hex(ofFileAt: sidecar) == record.writtenDigest)
    #expect(try judgment(in: sidecar).rating == 3)
    #expect(record.backupPath == nil)
    #expect(try workspace.stateFiles(SidecarWriter.backupDirectoryName).isEmpty)
    #expect(try workspace.stateFiles(SidecarWriter.intruderDirectoryName).isEmpty)
    #expect(try workspace.temporaryLeftovers().isEmpty)
    #expect(
      try Fixtures.sha256Hex(ofFileAt: workspace.image(imageName))
        == manifestDigests()[imageName])
    #expect(
      !FileManager.default.fileExists(
        atPath: SidecarNaming.legacyRootURL(for: workspace.image(imageName)).fileSystemPath))
    if existed {
      #expect(record.observedDigest == record.knownDigest)
      #expect(record.swappedOutDigest == (strategy == .swap ? record.observedDigest : nil))
    } else {
      #expect(record.knownDigest == nil)
      #expect(record.observedDigest == nil)
      #expect(record.swappedOutDigest == nil)
    }
    let entered = try #require(record.enteredAt)
    let released = try #require(record.releasedAt)
    #expect(entered <= released)
  }

  @Test(
    "foto.jpg e foto.heic producono due sidecar distinti e nessun foto.xmp (AC-3, AC-4)",
    arguments: ReplaceStrategy.allCases)
  func sameStemProducesDistinctSidecars(strategy: ReplaceStrategy) throws {
    let workspace = try Workspace()
    defer { workspace.remove() }

    let jpeg = try workspace.write(.setRating(2), Fixtures.fotoJPEG, strategy: strategy)
    let heic = try workspace.write(.setRating(4), Fixtures.fotoHEIC, strategy: strategy)

    #expect(jpeg.outcome == .written)
    #expect(heic.outcome == .written)
    let jpegSidecar = workspace.sidecar(Fixtures.fotoJPEG)
    let heicSidecar = workspace.sidecar(Fixtures.fotoHEIC)
    #expect(jpegSidecar.lastPathComponent == "foto.jpg.xmp")
    #expect(heicSidecar.lastPathComponent == "foto.heic.xmp")
    #expect(
      try Fixtures.sha256Hex(ofFileAt: jpegSidecar) != Fixtures.sha256Hex(ofFileAt: heicSidecar))
    #expect(try judgment(in: jpegSidecar).rating == 2)
    #expect(try judgment(in: heicSidecar).rating == 4)
    #expect(
      !FileManager.default.fileExists(
        atPath: workspace.folder.appending(path: "foto.xmp").fileSystemPath))
    let digests = try manifestDigests()
    for name in [Fixtures.fotoJPEG, Fixtures.fotoHEIC] {
      #expect(try Fixtures.sha256Hex(ofFileAt: workspace.image(name)) == digests[name])
    }
  }

  // MARK: Sidecar malformato (AC-9)

  @Test(
    "rotto.jpg dà malformato con il motivo, sidecar invariato, nessun residuo",
    arguments: ReplaceStrategy.allCases)
  func malformedSidecarIsReportedAndUntouched(strategy: ReplaceStrategy) throws {
    let workspace = try Workspace()
    defer { workspace.remove() }
    var reached: [WritePoint] = []

    let record = try workspace.write(
      .setRating(3), Fixtures.rottoImage, strategy: strategy,
      hooks: WriteHooks { reached.append($0) })

    let digests = try manifestDigests()
    #expect(record.outcome == .malformed)
    #expect(!(record.reason ?? "").isEmpty)
    #expect(reached.isEmpty)
    #expect(record.enteredAt == nil)
    #expect(record.writtenDigest == nil)
    #expect(record.backupPath == nil)
    #expect(
      try Fixtures.sha256Hex(ofFileAt: workspace.sidecar(Fixtures.rottoImage))
        == digests[Fixtures.rottoSidecar])
    #expect(
      try Fixtures.sha256Hex(ofFileAt: workspace.image(Fixtures.rottoImage))
        == digests[Fixtures.rottoImage])
    #expect(try workspace.temporaryLeftovers().isEmpty)
    #expect(try workspace.stateFiles(SidecarWriter.backupDirectoryName).isEmpty)
  }

  // MARK: P1, prima del controllo

  @Test(
    "un intruso a P1 che aggiunge il marchio si ribasa: marchio e rating nuovo nel file",
    arguments: ReplaceStrategy.allCases)
  func markAtP1IsRebased(strategy: ReplaceStrategy) throws {
    let workspace = try Workspace()
    defer { workspace.remove() }
    let sidecar = workspace.sidecar(Self.intrudedImage)
    var intruderDigest: String?

    let record = try workspace.write(
      .setRating(Self.benchRating), Self.intrudedImage, strategy: strategy,
      hooks: WriteHooks { point in
        guard point == .beforeCheck else { return }
        intruderDigest = try? Fixtures.sha256Hex(of: Intruder.addMark("P1", to: sidecar))
      })

    #expect(record.outcome == .rebased)
    #expect(record.observedDigest == intruderDigest)
    #expect(record.observedDigest != record.knownDigest)
    #expect(try mark(in: sidecar) == "P1")
    #expect(try judgment(in: sidecar).rating == Self.benchRating)
    #expect(try Fixtures.sha256Hex(ofFileAt: sidecar) == record.writtenDigest)
    #expect(record.backupPath == nil)
    #expect(try workspace.stateFiles(SidecarWriter.backupDirectoryName).isEmpty)
  }

  @Test(
    "un intruso a P1 che cambia xmp:Rating dà conflitto al controllo, senza scrittura né copia",
    arguments: ReplaceStrategy.allCases)
  func ratingChangeAtP1IsConflict(strategy: ReplaceStrategy) throws {
    let workspace = try Workspace()
    defer { workspace.remove() }
    let sidecar = workspace.sidecar(Self.intrudedImage)
    var intruderDigest: String?
    var reached: [WritePoint] = []

    let record = try workspace.write(
      .setRating(Self.benchRating), Self.intrudedImage, strategy: strategy,
      hooks: WriteHooks { point in
        reached.append(point)
        guard point == .beforeCheck else { return }
        intruderDigest = try? Fixtures.sha256Hex(of: Intruder.setRating(5, in: sidecar))
      })

    #expect(record.outcome == .conflictAtCheck)
    #expect(record.reason?.contains("xmp:Rating") == true)
    #expect(reached == [.beforeCheck, .afterVerify])
    #expect(intruderDigest != nil)
    #expect(try Fixtures.sha256Hex(ofFileAt: sidecar) == intruderDigest)
    #expect(try judgment(in: sidecar).rating == 5)
    #expect(record.writtenDigest == nil)
    #expect(record.backupPath == nil)
    #expect(try workspace.stateFiles(SidecarWriter.backupDirectoryName).isEmpty)
    #expect(try workspace.temporaryLeftovers().isEmpty)
  }

  // MARK: P2, fra controllo e sostituzione: controllo negativo

  @Test("controllo negativo: con rename un intruso a P2 è perso in silenzio")
  func markAtP2IsSilentlyLostWithRename() throws {
    let workspace = try Workspace()
    defer { workspace.remove() }
    let sidecar = workspace.sidecar(Self.intrudedImage)
    var intruded = false

    let record = try workspace.write(
      .setRating(Self.benchRating), Self.intrudedImage, strategy: .rename,
      hooks: WriteHooks { point in
        guard point == .betweenCheckAndReplace else { return }
        intruded = (try? Intruder.addMark("P2", to: sidecar)) != nil
      })

    #expect(intruded)
    #expect(record.outcome == .written)
    #expect(try mark(in: sidecar) == nil)
    #expect(try judgment(in: sidecar).rating == Self.benchRating)
    #expect(try Fixtures.sha256Hex(ofFileAt: sidecar) == record.writtenDigest)
    #expect(try workspace.stateFiles(SidecarWriter.backupDirectoryName).isEmpty)
    #expect(try workspace.stateFiles(SidecarWriter.intruderDirectoryName).isEmpty)
  }

  @Test("controllo negativo: con swap un intruso a P2 è rilevato alla sostituzione e conservato")
  func markAtP2IsDetectedWithSwap() throws {
    let workspace = try Workspace()
    defer { workspace.remove() }
    let sidecar = workspace.sidecar(Self.intrudedImage)
    var intruderDigest: String?

    let record = try workspace.write(
      .setRating(Self.benchRating), Self.intrudedImage, strategy: .swap,
      hooks: WriteHooks { point in
        guard point == .betweenCheckAndReplace else { return }
        intruderDigest = try? Fixtures.sha256Hex(of: Intruder.addMark("P2", to: sidecar))
      })

    #expect(record.outcome == .interferenceAtReplace)
    #expect(record.reason != nil)
    #expect(record.swappedOutDigest == intruderDigest)
    let intruders = try workspace.stateFiles(SidecarWriter.intruderDirectoryName)
    #expect(intruders.count == 1)
    let intruderFile = try #require(intruders.first)
    #expect(intruderFile.lastPathComponent == "\(sidecar.lastPathComponent).\(record.writeId)")
    #expect(try Fixtures.sha256Hex(ofFileAt: intruderFile) == intruderDigest)
    #expect(try mark(in: intruderFile) == "P2")
    let backupPath = try #require(record.backupPath)
    #expect(
      try Fixtures.sha256Hex(ofFileAt: URL(fileURLWithPath: backupPath)) == record.observedDigest)
    #expect(try Fixtures.sha256Hex(ofFileAt: sidecar) == record.writtenDigest)
    #expect(try workspace.temporaryLeftovers().isEmpty)
  }

  // MARK: P3, fra sostituzione e verifica

  @Test(
    "un intruso a P3 è rilevato alla verifica e la copia precedente è conservata",
    arguments: ReplaceStrategy.allCases)
  func markAtP3IsDetectedAtVerify(strategy: ReplaceStrategy) throws {
    let workspace = try Workspace()
    defer { workspace.remove() }
    let sidecar = workspace.sidecar(Self.intrudedImage)
    var intruderDigest: String?

    let record = try workspace.write(
      .setRating(Self.benchRating), Self.intrudedImage, strategy: strategy,
      hooks: WriteHooks { point in
        guard point == .betweenReplaceAndVerify else { return }
        intruderDigest = try? Fixtures.sha256Hex(of: Intruder.addMark("P3", to: sidecar))
      })

    #expect(record.outcome == .interferenceAtVerify)
    #expect(record.reason != nil)
    #expect(intruderDigest != nil)
    #expect(try Fixtures.sha256Hex(ofFileAt: sidecar) == intruderDigest)
    let backupPath = try #require(record.backupPath)
    #expect(backupPath.hasPrefix(workspace.state.fileSystemPath + "/"))
    #expect(
      try Fixtures.sha256Hex(ofFileAt: URL(fileURLWithPath: backupPath)) == record.observedDigest)
    #expect(try workspace.temporaryLeftovers().isEmpty)
  }

  // MARK: P4, dopo la verifica

  @Test(
    "un intruso a P4 non è rilevato dalla scrittura: scritto e copia eliminata",
    arguments: ReplaceStrategy.allCases)
  func markAtP4IsNotDetected(strategy: ReplaceStrategy) throws {
    let workspace = try Workspace()
    defer { workspace.remove() }
    let sidecar = workspace.sidecar(Self.intrudedImage)
    var intruded = false

    let record = try workspace.write(
      .setRating(Self.benchRating), Self.intrudedImage, strategy: strategy,
      hooks: WriteHooks { point in
        guard point == .afterVerify else { return }
        intruded = (try? Intruder.addMark("P4", to: sidecar)) != nil
      })

    #expect(intruded)
    #expect(record.outcome == .written)
    #expect(record.backupPath == nil)
    #expect(try workspace.stateFiles(SidecarWriter.backupDirectoryName).isEmpty)
    #expect(try mark(in: sidecar) == "P4")
    #expect(try Fixtures.sha256Hex(ofFileAt: sidecar) != record.writtenDigest)
  }
}
