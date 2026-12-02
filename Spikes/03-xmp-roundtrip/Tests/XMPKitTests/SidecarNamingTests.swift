import Foundation
import Testing

@testable import XMPKit

@Suite("Nome del sidecar (AC-3, AC-4)")
struct SidecarNamingTests {
  @Test(
    "il sidecar è il nome completo dell'immagine seguito da .xmp",
    arguments: [
      ("foto.jpg", "foto.jpg.xmp"),
      ("foto.heic", "foto.heic.xmp"),
      ("archivio.tar.gz", "archivio.tar.gz.xmp"),
    ])
  func sidecarAppendsXMPToFullName(image: String, sidecar: String) {
    let directory = URL(fileURLWithPath: "/tmp/cartella con spazi", isDirectory: true)
    let url = SidecarNaming.sidecarURL(
      for: directory.appending(path: image, directoryHint: .notDirectory))
    #expect(url.lastPathComponent == sidecar)
    #expect(url.deletingLastPathComponent().fileSystemPath == directory.fileSystemPath)
  }

  @Test("foto.jpg e foto.heic hanno sidecar distinti, e nessuno dei due è foto.xmp")
  func sameStemHasDistinctSidecars() {
    let jpeg = URL(fileURLWithPath: "/tmp/foto.jpg")
    let heic = URL(fileURLWithPath: "/tmp/foto.heic")
    let legacy = SidecarNaming.legacyRootURL(for: jpeg)
    #expect(SidecarNaming.sidecarURL(for: jpeg) != SidecarNaming.sidecarURL(for: heic))
    #expect(legacy.lastPathComponent == "foto.xmp")
    #expect(SidecarNaming.legacyRootURL(for: heic) == legacy)
    #expect(SidecarNaming.sidecarURL(for: jpeg) != legacy)
    #expect(SidecarNaming.sidecarURL(for: heic) != legacy)
  }
}
