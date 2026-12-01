import Foundation
import Testing

@testable import ProbeKit

/// Le prove di identità e della matrice sul volume interno e su un'immagine APFS di prova, con gli
/// oracoli della baseline: la rinomina conserva gli identificatori, `replaceItemAt` con
/// `UF_TRACKED` conserva il documento e cambia l'inode, la copia ha identificatori distinti.
@Suite("Prove di identità e della matrice", .serialized)
struct IdentityTrialsTests {
  /// Il binario `fsbench` costruito insieme alla suite: il processo figlio delle prove `M0x-ext`.
  static var fsbench: String {
    ProbePaths.packageRoot.appending(path: ".build/debug/fsbench", directoryHint: .notDirectory)
      .fileSystemPath
  }

  /// La configurazione di `apfs-local` sotto la directory dei dati temporanea, con la radice creata.
  static func localConfig() throws -> ClassConfig {
    let root = ProbePaths.dataDirectory.appending(
      path: "local/\(VolumeClass.apfsLocal.rootName)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return ClassConfig(volumeClass: .apfsLocal, root: root.fileSystemPath)
  }

  static func cell(
    _ cells: [IdentityCell], _ scenario: Scenario, _ primitive: Primitive
  ) -> IdentityCell? {
    cells.first { $0.scenario == scenario && $0.primitive == primitive }
  }

  /// I file regolari rimasti sotto `root`: le prove li devono rimuovere tutti.
  static func leftoverFiles(under root: URL) -> [String] {
    let enumerator = FileManager.default.enumerator(
      at: root, includingPropertiesForKeys: [.isRegularFileKey])
    return (enumerator?.allObjects as? [URL] ?? []).filter {
      (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }.map(\.fileSystemPath)
  }

  @Test("A1 su apfs-local, 1 ripetizione: fileId, documentId e resourceId sopravvivono")
  func renameOnLocalKeepsIdentifiers() throws {
    try withTemporaryDataDirectory { _ in
      let local = try Self.localConfig()
      var lines: [String] = []
      let cells = try IdentityTrials.run(
        volumeClass: .apfsLocal, config: VolumeConfig(classes: [local]), repetitions: 1,
        scenarios: [.rename], allowVirtual: true, print: { lines.append($0) })

      #expect(cells.count == Primitive.allCases.count)
      for primitive in [Primitive.fileId, .documentId, .resourceId] {
        let cell = Self.cell(cells, .rename, primitive)
        #expect(cell?.verdicts == [Verdict(rep: 1, outcome: .sopravvive)], "\(primitive)")
      }
      #expect(lines.count == 1)
      #expect(lines.first?.hasPrefix("PROVA apfs-local A1-rename #1 resourceId=") == true)
      #expect(lines.first?.contains("fileId=sopravvive documentId=sopravvive") == true)
      #expect(Self.leftoverFiles(under: local.rootURL).isEmpty)
    }
  }

  @Test("A3 e A4 su apfs-local senza destinazione: non-applicabile, con il motivo")
  func notApplicableOnLocal() throws {
    try withTemporaryDataDirectory { _ in
      let local = try Self.localConfig()
      var lines: [String] = []
      let cells = try IdentityTrials.run(
        volumeClass: .apfsLocal, config: VolumeConfig(classes: [local]), repetitions: 1,
        scenarios: [.moveCrossVolume, .unmountRemount], allowVirtual: true,
        print: { lines.append($0) })

      for primitive in Primitive.allCases {
        #expect(
          Self.cell(cells, .unmountRemount, primitive)?.verdicts == [
            Verdict(
              rep: 1, outcome: .nonApplicabile, reason: MountControl.localNotApplicableReason)
          ])
        #expect(
          Self.cell(cells, .moveCrossVolume, primitive)?.verdicts == [
            Verdict(
              rep: 1, outcome: .nonApplicabile, reason: CrossVolumeTarget.notConfiguredReason)
          ])
      }
      #expect(lines.contains { $0.hasPrefix("PROVA apfs-local A4-unmount-remount #1 ") })
      #expect(lines.allSatisfy { !$0.contains("perso") && !$0.contains("sopravvive") })
      #expect(Self.leftoverFiles(under: local.rootURL).isEmpty)
    }
  }

  @Test("M04a su apfs-local: documentId sopravvive e fileId è perso, da un processo figlio")
  func safeSaveCocoaKeepsDocumentId() throws {
    try withTemporaryDataDirectory { _ in
      let local = try Self.localConfig()
      var lines: [String] = []
      let trials = try MatrixTrials.run(
        volumeClass: .apfsLocal, config: VolumeConfig(classes: [local]), repetitions: 1,
        trials: [.m04a], allowVirtual: true, executable: Self.fsbench,
        print: { lines.append($0) })

      let rep = try #require(trials.first?.reps.first)
      #expect(trials.first?.row == 4)
      #expect(rep.primitives["documentId"] == .sopravvive)
      #expect(rep.primitives["fileId"] == .perso)
      #expect(rep.sidecarAccanto)
      #expect(rep.distinctFromOriginal == nil)
      #expect(lines.first?.contains("documentId=sopravvive") == true)
      #expect(lines.first?.hasSuffix("sidecarAccanto=sì") == true)
      #expect(Self.leftoverFiles(under: local.rootURL).isEmpty)
    }
  }

  @Test("M05 su apfs-local: la copia ha identificatori distinti dall'originale")
  func copyIsDistinct() throws {
    try withTemporaryDataDirectory { _ in
      let local = try Self.localConfig()
      var lines: [String] = []
      let trials = try MatrixTrials.run(
        volumeClass: .apfsLocal, config: VolumeConfig(classes: [local]), repetitions: 1,
        trials: [.m05], allowVirtual: true, executable: Self.fsbench,
        print: { lines.append($0) })

      let rep = try #require(trials.first?.reps.first)
      #expect(rep.distinctFromOriginal == true)
      #expect(rep.sidecarAccanto)
      #expect(lines.first?.hasSuffix("copiaDistinta=sì") == true)
      #expect(Self.leftoverFiles(under: local.rootURL).isEmpty)
    }
  }

  @Test("M07 senza destinazione: non-applicabile con il motivo, senza file creati")
  func crossVolumeMatrixWithoutTarget() throws {
    try withTemporaryDataDirectory { _ in
      let local = try Self.localConfig()
      let trials = try MatrixTrials.run(
        volumeClass: .apfsLocal, config: VolumeConfig(classes: [local]), repetitions: 1,
        trials: [.m07], allowVirtual: true, executable: Self.fsbench, print: { _ in })

      let rep = try #require(trials.first?.reps.first)
      #expect(rep.primitives.values.allSatisfy { $0 == .nonApplicabile })
      #expect(rep.primitives.count == Primitive.allCases.count)
      #expect(
        rep.reasons?.values.allSatisfy { $0 == CrossVolumeTarget.notConfiguredReason } == true)
      #expect(Self.leftoverFiles(under: local.rootURL).isEmpty)
    }
  }

  @Test("una classe non configurata è rifiutata prima di creare file")
  func unconfiguredClassIsRefused() throws {
    #expect(throws: TrialError.notConfigured(.externalAPFS)) {
      try IdentityTrials.run(
        volumeClass: .externalAPFS, config: VolumeConfig(), repetitions: 1, allowVirtual: true,
        print: { _ in })
    }
  }

  @Test("A3 e A4 sull'immagine APFS come external-apfs: si completano e il volume resta montato")
  func crossVolumeAndRemountOnImage() throws {
    try withTemporaryDataDirectory { _ in
      let image = try TestImage.make(
        format: .apfs, volumeName: VolumeClass.externalAPFS.expectedVolumeName!,
        suite: "identity")
      defer { image.eject() }
      let root = try image.makeRoot()
      let device = VolumeInspector.inspect(
        ClassConfig(volumeClass: .externalAPFS, root: root.fileSystemPath)
      ).deviceIdentifier
      let local = try Self.localConfig()
      let config = VolumeConfig(classes: [
        local,
        ClassConfig(
          volumeClass: .externalAPFS, root: root.fileSystemPath, deviceIdentifier: device),
      ])
      var lines: [String] = []
      let cells = try IdentityTrials.run(
        volumeClass: .externalAPFS, config: config, repetitions: 1,
        scenarios: [.moveCrossVolume, .unmountRemount], allowVirtual: true,
        print: { lines.append($0) })

      #expect(cells.count == 2 * Primitive.allCases.count)
      for cell in cells {
        #expect(cell.verdicts.count == 1)
        #expect(cell.verdicts.allSatisfy { $0.outcome != .nonApplicabile }, "\(cell)")
      }
      #expect(
        Self.cell(cells, .moveCrossVolume, .volumeUuid)?.verdicts.first?.outcome == .perso)
      #expect(
        Self.cell(cells, .unmountRemount, .volumeUuid)?.verdicts.first?.outcome == .sopravvive)
      #expect(lines.count == 2)
      #expect(VolumeInspector.isReadableDirectory(root.fileSystemPath), "volume di nuovo montato")
      let mounts = try ProcessRunner.runChecked("/sbin/mount", [])
      #expect(mounts.contains(image.mountPoint.fileSystemPath))
      #expect(Self.leftoverFiles(under: root).isEmpty)
      #expect(Self.leftoverFiles(under: local.rootURL).isEmpty)
    }
  }
}
