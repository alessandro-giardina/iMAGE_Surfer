import Foundation
import Testing

@testable import ProbeKit

@Suite("Smontaggio e rimontaggio per classe", .serialized)
struct MountControlTests {
  @Test("un ciclo external-apfs sull'immagine APFS, con l'eccezione, lascia la radice leggibile")
  func externalAPFSCycle() throws {
    let image = try TestImage.make(format: .apfs, volumeName: "SPIKE02APFS", suite: "mount")
    defer { image.eject() }
    let root = try image.makeRoot()
    let sentinel = root.appending(path: "sentinella.txt", directoryHint: .notDirectory)
    try Data("prima del ciclo\n".utf8).write(to: sentinel)
    let before = VolumeInspector.inspect(
      ClassConfig(volumeClass: .externalAPFS, root: root.fileSystemPath))
    let config = VolumeConfig(classes: [
      ClassConfig(
        volumeClass: .externalAPFS, root: root.fileSystemPath,
        deviceIdentifier: before.deviceIdentifier)
    ])

    let result = try MountControl.cycle(for: .externalAPFS, config: config, allowVirtual: true)

    #expect(VolumeInspector.isReadableDirectory(root.fileSystemPath))
    #expect(try Data(contentsOf: sentinel) == Data("prima del ciclo\n".utf8))
    #expect(result.unmountMs > 0)
    #expect(result.remountMs > 0)
    #expect(result.testOnly)
    #expect(result.facts.volumeClass == "external-apfs")
    #expect(result.facts.volumeUUID == before.facts.volumeUUID)
    #expect(result.facts.format == "apfs")
  }

  @Test("lo smontaggio di apfs-local non è applicabile, con il motivo")
  func localIsNotApplicable() {
    let config = VolumeConfig(classes: [
      ClassConfig(volumeClass: .apfsLocal, root: "/private/tmp/spike02")
    ])
    #expect(
      throws: MountControlError.notApplicable("volume dati di sistema interno, non smontabile")
    ) {
      try MountControl.cycle(for: .apfsLocal, config: config)
    }
  }

  @Test("una classe non configurata fallisce senza smontare nulla")
  func unconfiguredClassFails() {
    #expect(throws: MountControlError.failed("classe external-exfat non configurata")) {
      try MountControl.cycle(for: .externalExFAT, config: VolumeConfig(), allowVirtual: true)
    }
  }

  @Test(
    "senza l'eccezione, il ciclo su un'immagine disco è rifiutato dalla guardia prima di smontare")
  func externalCycleRefusedWithoutException() throws {
    let image = try TestImage.make(format: .apfs, volumeName: "SPIKE02APFS", suite: "mount")
    defer { image.eject() }
    let root = try image.makeRoot()
    let config = VolumeConfig(classes: [
      ClassConfig(volumeClass: .externalAPFS, root: root.fileSystemPath)
    ])
    #expect(throws: MountControlError.self) {
      try MountControl.cycle(for: .externalAPFS, config: config, allowVirtual: false)
    }
    #expect(VolumeInspector.isReadableDirectory(root.fileSystemPath), "il volume resta montato")
  }
}
