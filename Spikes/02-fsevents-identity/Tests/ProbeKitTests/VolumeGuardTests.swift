import Foundation
import Testing

@testable import ProbeKit

@Suite("Guardie delle classi di volume", .serialized)
struct VolumeGuardTests {
  /// Un'ispezione costruita a mano, per provare una regola alla volta.
  private static func inspection(
    _ volumeClass: VolumeClass, root: String, format: String?, volumeName: String? = nil,
    isLocal: Bool? = true, isInternal: Bool? = nil, physicalDisk: String? = nil,
    busProtocol: String? = nil
  ) -> VolumeInspection {
    VolumeInspection(
      facts: VolumeFacts(
        volumeClass: volumeClass.rawValue, root: root, format: format, isLocal: isLocal,
        isInternal: isInternal, physicalDisk: physicalDisk, busProtocol: busProtocol),
      rootPresent: true, probedPath: root, volumeName: volumeName)
  }

  /// Una directory nuova sul volume dati interno, sotto `.data/tests/`.
  private static func internalDirectory() throws -> URL {
    let directory = ProbePaths.packageRoot.appending(
      path: ".data/tests/guard-\(UUID().uuidString)/spike02", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  // MARK: - apfs-local

  @Test("apfs-local con la radice fuori da <dati>/local è rifiutata")
  func localOutsideDataIsRefused() throws {
    try withTemporaryDataDirectory { _ in
      let outside = "/private/tmp/altrove/spike02"
      let config = ClassConfig(volumeClass: .apfsLocal, root: outside)
      let outcome = VolumeGuard.check(
        .apfsLocal, config: config,
        facts: Self.inspection(.apfsLocal, root: outside, format: "apfs"))
      guard case .refused(let reason) = outcome else {
        Issue.record("atteso un rifiuto, ottenuto \(outcome)")
        return
      }
      #expect(reason.contains("fuori da"))

      let inside = ProbePaths.dataDirectory.appending(path: "local/spike02").fileSystemPath
      let accepted = VolumeGuard.check(
        .apfsLocal, config: ClassConfig(volumeClass: .apfsLocal, root: inside),
        facts: Self.inspection(.apfsLocal, root: inside, format: "apfs"))
      #expect(accepted == .ok(testOnly: false))
    }
  }

  @Test("apfs-local su un file system diverso da apfs è rifiutata")
  func localOnOtherFormatIsRefused() throws {
    try withTemporaryDataDirectory { _ in
      let inside = ProbePaths.dataDirectory.appending(path: "local/spike02").fileSystemPath
      let outcome = VolumeGuard.check(
        .apfsLocal, config: ClassConfig(volumeClass: .apfsLocal, root: inside),
        facts: Self.inspection(.apfsLocal, root: inside, format: "exfat"))
      #expect(!outcome.isOK)
    }
  }

  // MARK: - Esterni

  @Test("una classe esterna su un volume interno è rifiutata")
  func externalOnInternalVolumeIsRefused() throws {
    let directory = try Self.internalDirectory()
    defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
    let config = ClassConfig(volumeClass: .externalAPFS, root: directory.fileSystemPath)
    let real = VolumeGuard.check(
      .externalAPFS, config: config, facts: VolumeInspector.inspect(config), allowVirtual: true)
    #expect(!real.isOK, "il volume dati interno non è SPIKE02APFS")

    // Anche con il nome e il formato giusti, il disco fisico interno è rifiutato.
    let named = Self.inspection(
      .externalAPFS, root: directory.fileSystemPath, format: "apfs", volumeName: "SPIKE02APFS",
      isInternal: true, physicalDisk: "disk0", busProtocol: "Apple Fabric")
    let outcome = VolumeGuard.check(
      .externalAPFS, config: config, facts: named, allowVirtual: true)
    guard case .refused(let reason) = outcome else {
      Issue.record("atteso un rifiuto, ottenuto \(outcome)")
      return
    }
    #expect(reason.contains("Internal = true"))
  }

  @Test("una classe esterna su un'immagine disco è rifiutata senza l'eccezione")
  func externalOnDiskImageIsRefusedWithoutException() throws {
    let image = try TestImage.make(format: .apfs, volumeName: "SPIKE02APFS", suite: "guard")
    defer { image.eject() }
    let root = try image.makeRoot()
    let config = ClassConfig(volumeClass: .externalAPFS, root: root.fileSystemPath)
    let outcome = VolumeGuard.check(
      .externalAPFS, config: config, facts: VolumeInspector.inspect(config), allowVirtual: false)
    guard case .refused(let reason) = outcome else {
      Issue.record("atteso un rifiuto, ottenuto \(outcome)")
      return
    }
    #expect(reason.contains("Disk Image"))
  }

  @Test("con l'eccezione, un'immagine APFS SPIKE02APFS è accettata e marcata testOnly")
  func apfsImageIsAcceptedWithException() throws {
    let image = try TestImage.make(format: .apfs, volumeName: "SPIKE02APFS", suite: "guard")
    defer { image.eject() }
    let root = try image.makeRoot()
    let config = ClassConfig(volumeClass: .externalAPFS, root: root.fileSystemPath)
    let outcome = VolumeGuard.check(
      .externalAPFS, config: config, facts: VolumeInspector.inspect(config), allowVirtual: true)
    #expect(outcome == .ok(testOnly: true))
    #expect(outcome.terminalValue == "ok")

    // La stessa immagine non vale come ExFAT: nome e formato sono di un'altra classe.
    let asExFAT = ClassConfig(volumeClass: .externalExFAT, root: root.fileSystemPath)
    #expect(
      !VolumeGuard.check(
        .externalExFAT, config: asExFAT, facts: VolumeInspector.inspect(asExFAT),
        allowVirtual: true
      ).isOK)
  }

  // MARK: - Drive e SMB

  @Test("una radice Drive fuori da CloudStorage/GoogleDrive-* è rifiutata")
  func driveOutsideCloudStorageIsRefused() {
    let home = FileManager.default.homeDirectoryForCurrentUser.fileSystemPath
    let refused = [
      "/private/tmp/My Drive/iMAGE-Surfer-Spike02",
      "\(home)/Library/CloudStorage/OneDrive-Personale/My Drive/iMAGE-Surfer-Spike02",
      "\(home)/Library/CloudStorage/GoogleDrive-a@b.it/Shared drives/iMAGE-Surfer-Spike02",
      "\(home)/Library/CloudStorage/GoogleDrive-a@b.it/My Drive/altro",
    ]
    for root in refused {
      let config = ClassConfig(volumeClass: .syncGDrive, root: root)
      let outcome = VolumeGuard.check(
        .syncGDrive, config: config, facts: Self.inspection(.syncGDrive, root: root, format: "apfs")
      )
      #expect(!outcome.isOK, "\(root)")
    }
    let accepted = "\(home)/Library/CloudStorage/GoogleDrive-a@b.it/My Drive/iMAGE-Surfer-Spike02"
    #expect(
      VolumeGuard.check(
        .syncGDrive, config: ClassConfig(volumeClass: .syncGDrive, root: accepted),
        facts: Self.inspection(.syncGDrive, root: accepted, format: "apfs")) == .ok(testOnly: false)
    )
  }

  @Test("network-smb su un volume apfs è rifiutata")
  func smbOnAPFSIsRefused() throws {
    let directory = try Self.internalDirectory()
    defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
    let config = ClassConfig(
      volumeClass: .networkSMB, root: directory.fileSystemPath,
      mountPoint: directory.deletingLastPathComponent().fileSystemPath,
      backingDir: directory.deletingLastPathComponent().fileSystemPath)
    let (inspection, outcome) = VolumeGuard.verify(config)
    #expect(inspection.facts.format == "apfs")
    guard case .refused(let reason) = outcome else {
      Issue.record("atteso un rifiuto, ottenuto \(outcome)")
      return
    }
    #expect(reason.contains("smbfs"))
  }

  @Test("una radice assente è rifiutata senza guardare il volume")
  func absentRootIsRefused() {
    let config = ClassConfig(
      volumeClass: .externalAPFS, root: "/Volumes/SPIKE02APFS-assente-\(UUID().uuidString)/spike02")
    let (inspection, outcome) = VolumeGuard.verify(config, allowVirtual: true)
    #expect(!inspection.rootPresent)
    #expect(outcome == .refused("radice assente: \(config.root)"))
  }
}
