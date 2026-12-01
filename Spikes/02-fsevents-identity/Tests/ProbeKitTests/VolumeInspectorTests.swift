import Foundation
import Testing

@testable import ProbeKit

/// Gli oracoli sono i fatti della sonda della baseline (2026-11-16 e 2026-11-26).
@Suite("Ispezione dei volumi", .serialized)
struct VolumeInspectorTests {
  @Test("l'immagine ExFAT non ha identificatori persistenti ma ha l'archivio FSEvents")
  func exfatImage() throws {
    let name = try #require(VolumeClass.externalExFAT.expectedVolumeName)
    let image = try TestImage.make(format: .exfat, volumeName: name, suite: "inspector")
    defer { image.eject() }
    let root = try image.makeRoot()
    let inspection = VolumeInspector.inspect(
      ClassConfig(volumeClass: .externalExFAT, root: root.fileSystemPath))
    let facts = inspection.facts

    #expect(inspection.rootPresent)
    #expect(inspection.volumeName == name)
    #expect(facts.format == "exfat")
    #expect(facts.supportsPersistentIDs == false)
    #expect(facts.fsEventsStoreUUID != nil)
    // ExFAT: il disco fisico è direttamente il ParentWholeDisk del volume.
    #expect(facts.physicalDisk != nil)
    #expect(facts.physicalDisk == inspection.volumeParentWholeDisk)
    #expect(facts.physicalDisk == image.wholeDisk)
    #expect(facts.busProtocol == "Disk Image")
    #expect(facts.isInternal == false)
  }

  @Test("l'immagine APFS senza --nobrowse ha l'archivio FSEvents, e il disco fisico è il suo")
  func apfsImage() throws {
    let image = try TestImage.make(format: .apfs, volumeName: "SPIKE02APFS", suite: "inspector")
    defer { image.eject() }
    let root = try image.makeRoot()
    let inspection = VolumeInspector.inspect(
      ClassConfig(volumeClass: .externalAPFS, root: root.fileSystemPath))
    let facts = inspection.facts

    #expect(facts.format == "apfs")
    #expect(facts.supportsPersistentIDs == true)
    #expect(facts.fsEventsStoreUUID != nil)
    #expect(inspection.volumeName == "SPIKE02APFS")
    #expect(inspection.deviceIdentifier != nil)
    // APFS: il ParentWholeDisk del volume è il contenitore sintetizzato; la risalita passa da
    // APFSPhysicalStores fino al disco dell'immagine.
    #expect(facts.physicalDisk != nil)
    #expect(facts.physicalDisk != inspection.volumeParentWholeDisk)
    #expect(facts.physicalDisk == image.wholeDisk)
    #expect(facts.busProtocol == "Disk Image")
    #expect(facts.virtualOrPhysical == "Virtual")
  }

  @Test("una directory interna è interna, locale e con identificatori persistenti")
  func internalDirectory() throws {
    let directory = ProbePaths.packageRoot.appending(
      path: ".data/tests/inspector-\(UUID().uuidString)/spike02", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
    let facts = VolumeInspector.facts(
      for: ClassConfig(volumeClass: .apfsLocal, root: directory.fileSystemPath))

    #expect(facts.volumeClass == "apfs-local")
    #expect(facts.root == directory.fileSystemPath)
    #expect(facts.isInternal == true)
    #expect(facts.isLocal == true)
    #expect(facts.format == "apfs")
    #expect(facts.volumeUUID != nil)
    #expect(facts.fsEventsStoreUUID != nil)
    #expect(facts.supportsPersistentIDs == true)
    // Il disco fisico si legge solo per le classi esterne.
    #expect(facts.physicalDisk == nil)
  }

  @Test("SMB_VERSION si legge dall'uscita di smbutil statshares")
  func smbVersionParsing() {
    let output = """
      ==================================================================================================
      SHARE                         ATTRIBUTE TYPE                VALUE
      ==================================================================================================
      spike02
                                    SERVER_NAME                   127.0.0.1
                                    USER_ID                       501
                                    SMB_NEGOTIATE                 SMBV_NEG_SMB1_ENABLED
                                    SMB_VERSION                   SMB_3.1.1
                                    SMB_ENCRYPT_ALGORITHMS        AES_128_CCM_ENABLED
      """
    #expect(VolumeInspector.parseSMBVersion(output) == "SMB_3.1.1")
    #expect(VolumeInspector.parseSMBVersion("nessuna condivisione") == nil)
  }
}
