import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import XMPKit

@Suite("Fixture versionate del banco (AC-1)")
struct FixtureTests {
  @Test("le fixture del repository coincidono con MANIFEST.json, che elenca 10 file ordinati")
  func repositoryFixturesMatchManifest() throws {
    let manifest = try verifyFixtures(at: XMPPaths.fixtures)
    #expect(manifest.files.count == 10)
    #expect(manifest.files.map(\.path) == Fixtures.allFiles)
    #expect(manifest.files.map(\.path) == manifest.files.map(\.path).sorted())
  }

  @Test(
    "ogni immagine è 64×48 nel formato dichiarato",
    arguments: Fixtures.images.map(\.fileName))
  func imageHasDeclaredSizeAndFormat(fileName: String) throws {
    let image = try #require(Fixtures.images.first { $0.fileName == fileName })
    let url = XMPPaths.fixtures.appending(path: fileName, directoryHint: .notDirectory)
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    #expect(CGImageSourceGetType(source) as String? == image.typeIdentifier)
    let properties = try #require(
      CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    #expect(properties[kCGImagePropertyPixelWidth] as? Int == Fixtures.imageWidth)
    #expect(properties[kCGImagePropertyPixelHeight] as? Int == Fixtures.imageHeight)
  }

  @Test("foto.jpg e foto.heic hanno la stessa radice e formati diversi")
  func sameStemDifferentFormats() {
    let jpeg = URL(filePath: Fixtures.fotoJPEG)
    let heic = URL(filePath: Fixtures.fotoHEIC)
    #expect(jpeg.deletingPathExtension().lastPathComponent == "foto")
    #expect(heic.deletingPathExtension().lastPathComponent == "foto")
    let types = Set(
      Fixtures.images.filter { [Fixtures.fotoJPEG, Fixtures.fotoHEIC].contains($0.fileName) }
        .map(\.typeIdentifier))
    #expect(types == [UTType.jpeg.identifier, UTType.heic.identifier])
  }

  @Test(
    "i tre sidecar validi si analizzano con XMLDocument",
    arguments: [Fixtures.rossoSidecar, Fixtures.ignotiSidecar, Fixtures.estraneoSidecar])
  func validSidecarsParse(fileName: String) throws {
    let data = try Data(
      contentsOf: XMPPaths.fixtures.appending(path: fileName, directoryHint: .notDirectory))
    let document = try XMLDocument(data: data, options: [.nodePreserveAll])
    #expect(document.rootElement()?.name == "x:xmpmeta")
  }

  @Test("rotto.jpg.xmp non si analizza con XMLDocument")
  func malformedSidecarDoesNotParse() throws {
    let data = try Data(
      contentsOf: XMPPaths.fixtures.appending(
        path: Fixtures.rottoSidecar, directoryHint: .notDirectory))
    #expect(throws: (any Error).self) {
      _ = try XMLDocument(data: data, options: [.nodePreserveAll])
    }
  }

  @Test("i sidecar scritti a mano dichiarano i valori attesi dalle prove")
  func handWrittenSidecarsHaveDeclaredValues() throws {
    func text(_ name: String) throws -> String {
      try String(
        contentsOf: XMPPaths.fixtures.appending(path: name, directoryHint: .notDirectory),
        encoding: .utf8)
    }
    let rosso = try text(Fixtures.rossoSidecar)
    #expect(rosso.contains("xmp:Rating=\"2\""))
    #expect(rosso.contains("xmp:Label=\"Red\""))

    let estraneo = try text(Fixtures.estraneoSidecar)
    #expect(estraneo.contains("xmp:Rating=\"3\""))
    #expect(estraneo.contains("<xmp:Label>Reject</xmp:Label>"))

    let ignoti = try text(Fixtures.ignotiSidecar)
    #expect(ignoti.hasPrefix("<?xpacket begin=\"\u{FEFF}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>"))
    #expect(!ignoti.contains("<?xml"))
    let padding = String(repeating: String(repeating: " ", count: 100) + "\n", count: 10)
    #expect(ignoti.hasSuffix("</x:xmpmeta>\n" + padding + "<?xpacket end=\"w\"?>"))

    let rotto = try text(Fixtures.rottoSidecar)
    // Lo stesso inizio di rosso.jpg.xmp, troncato subito dopo `rdf:about=""`.
    #expect(rosso.hasPrefix(rotto))
    #expect(rotto.hasSuffix("<rdf:Description rdf:about=\"\"\n"))
  }

  @Test("un byte modificato in ignoti.jpg.xmp fa fallire la verifica nominando quel file")
  func modifiedByteIsNamed() throws {
    let copy = try fixtureCopy()
    defer { try? FileManager.default.removeItem(at: copy) }
    // Controllo: la copia intatta passa, quindi il fallimento viene solo dalla modifica.
    try verifyFixtures(at: copy)

    let target = copy.appending(path: Fixtures.ignotiSidecar, directoryHint: .notDirectory)
    var data = try Data(contentsOf: target)
    data[data.startIndex + data.count / 2] ^= 0x01
    try data.write(to: target)

    let error = #expect(throws: FixtureError.self) { try verifyFixtures(at: copy) }
    #expect(error?.path == Fixtures.ignotiSidecar)
    #expect(error?.description.contains(Fixtures.ignotiSidecar) == true)
  }

  @Test("un file assente dal manifest fa fallire la verifica nominando quel file")
  func unlistedFileIsNamed() throws {
    let copy = try fixtureCopy()
    defer { try? FileManager.default.removeItem(at: copy) }
    try Data("estraneo\n".utf8).write(
      to: copy.appending(path: "foto.xmp", directoryHint: .notDirectory))

    let error = #expect(throws: FixtureError.self) { try verifyFixtures(at: copy) }
    #expect(error == .unlistedFile(path: "foto.xmp"))
  }

  @Test("la generazione è deterministica, e senza force rifiuta di sovrascrivere")
  func generationIsDeterministicAndRefusesOverwrite() throws {
    let copy = try fixtureCopy()
    defer { try? FileManager.default.removeItem(at: copy) }
    let versioned = try verifyFixtures(at: copy)

    let error = #expect(throws: FixtureError.self) { try makeFixtures(into: copy, force: false) }
    #expect(error == .alreadyExists(path: Fixtures.images[0].fileName))

    let regenerated = try makeFixtures(into: copy, force: true)
    #expect(regenerated == versioned)
  }

  @Test("la generazione fallisce, senza scrivere nulla, se manca un sidecar scritto a mano")
  func generationRequiresHandWrittenSidecars() throws {
    let copy = try fixtureCopy()
    defer { try? FileManager.default.removeItem(at: copy) }
    let manifestURL = copy.appending(
      path: Fixtures.manifestFileName, directoryHint: .notDirectory)
    let manifestBefore = try Data(contentsOf: manifestURL)
    try FileManager.default.removeItem(
      at: copy.appending(path: Fixtures.rottoSidecar, directoryHint: .notDirectory))

    let error = #expect(throws: FixtureError.self) { try makeFixtures(into: copy, force: true) }
    #expect(error == .missingSidecar(path: Fixtures.rottoSidecar))
    #expect(try Data(contentsOf: manifestURL) == manifestBefore)
  }

  @Test("xmpbench verify-fixtures sul binario reale esce con 0 e conta 10 file")
  func verifyFixturesBinary() throws {
    let result = try runXmpbench(["verify-fixtures"], timeout: 60)
    #expect(result.status == 0, "stderr: \(result.stderr)")
    #expect(result.stdout == "FIXTURE ok 10 file\n")
  }
}
