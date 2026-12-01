import Foundation
import ImageIO
import Testing

@testable import ProbeKit

@Suite("Fixture versionate del banco")
struct FixtureTests {
  @Test("le fixture del repository coincidono con MANIFEST.json")
  func repositoryFixturesMatchManifest() throws {
    let manifest = try verifyFixtures(at: ProbePaths.fixtures)
    #expect(manifest.files.map(\.path) == [Fixtures.imageFileName, Fixtures.sidecarFileName])
    #expect(manifest.files.map(\.path) == manifest.files.map(\.path).sorted())
  }

  @Test("l'immagine della fixture è 64×48 con il DateTimeOriginal EXIF dichiarato")
  func imageHasDeclaredSizeAndExif() throws {
    let url = ProbePaths.fixtures.appending(
      path: Fixtures.imageFileName, directoryHint: .notDirectory)
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    let properties = try #require(
      CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    #expect(properties[kCGImagePropertyPixelWidth] as? Int == Fixtures.imageWidth)
    #expect(properties[kCGImagePropertyPixelHeight] as? Int == Fixtures.imageHeight)
    let exif = try #require(properties[kCGImagePropertyExifDictionary] as? [CFString: Any])
    #expect(exif[kCGImagePropertyExifDateTimeOriginal] as? String == Fixtures.dateTimeOriginal)
  }

  @Test("il sidecar della fixture dichiara xmp:Rating 3")
  func sidecarHasRating() throws {
    let url = ProbePaths.fixtures.appending(
      path: Fixtures.sidecarFileName, directoryHint: .notDirectory)
    let text = try String(contentsOf: url, encoding: .utf8)
    #expect(text.hasPrefix("<x:xmpmeta xmlns:x=\"adobe:ns:meta/\">"))
    #expect(text.contains("<xmp:Rating>3</xmp:Rating>"))
  }

  @Test("un byte modificato in IMG_0001.xmp fa fallire la verifica nominando quel file")
  func modifiedByteIsNamed() throws {
    let copy = try fixtureCopy()
    defer { try? FileManager.default.removeItem(at: copy) }
    // Controllo: la copia intatta passa, quindi il fallimento viene solo dalla modifica.
    try verifyFixtures(at: copy)

    let target = copy.appending(path: Fixtures.sidecarFileName, directoryHint: .notDirectory)
    var data = try Data(contentsOf: target)
    data[data.startIndex + data.count / 2] ^= 0x01
    try data.write(to: target)

    let error = #expect(throws: FixtureError.self) { try verifyFixtures(at: copy) }
    #expect(error?.path == Fixtures.sidecarFileName)
    #expect(error?.description.contains(Fixtures.sidecarFileName) == true)
  }

  @Test("un file assente dal manifest fa fallire la verifica nominando quel file")
  func unlistedFileIsNamed() throws {
    let copy = try fixtureCopy()
    defer { try? FileManager.default.removeItem(at: copy) }
    try Data("estraneo\n".utf8).write(
      to: copy.appending(path: "IMG_0002.xmp", directoryHint: .notDirectory))

    let error = #expect(throws: FixtureError.self) { try verifyFixtures(at: copy) }
    #expect(error == .unlistedFile(path: "IMG_0002.xmp"))
  }

  @Test("la generazione è deterministica, e senza force rifiuta di sovrascrivere")
  func generationIsDeterministicAndRefusesOverwrite() throws {
    let copy = try fixtureCopy()
    defer { try? FileManager.default.removeItem(at: copy) }
    let versioned = try verifyFixtures(at: copy)

    let error = #expect(throws: FixtureError.self) { try makeFixtures(into: copy, force: false) }
    #expect(error == .alreadyExists(path: Fixtures.imageFileName))

    let regenerated = try makeFixtures(into: copy, force: true)
    #expect(regenerated == versioned)
  }

  @Test("lo stesso seed dà lo stesso JPEG di rumore, con il DateTimeOriginal della fixture")
  func noiseJPEGIsDeterministic() throws {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "spike02-noise-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let first = directory.appending(path: "a.jpg", directoryHint: .notDirectory)
    let second = directory.appending(path: "b.jpg", directoryHint: .notDirectory)
    let other = directory.appending(path: "c.jpg", directoryHint: .notDirectory)

    let size = try makeNoiseJPEG(at: first, width: 120, height: 90, quality: 0.9, seed: 7)
    try makeNoiseJPEG(at: second, width: 120, height: 90, quality: 0.9, seed: 7)
    try makeNoiseJPEG(at: other, width: 120, height: 90, quality: 0.9, seed: 8)

    #expect(try Data(contentsOf: first) == Data(contentsOf: second))
    #expect(try Data(contentsOf: first) != Data(contentsOf: other))
    #expect(size == Int64(try Data(contentsOf: first).count))
    let source = try #require(CGImageSourceCreateWithURL(first as CFURL, nil))
    let properties = try #require(
      CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    let exif = try #require(properties[kCGImagePropertyExifDictionary] as? [CFString: Any])
    #expect(exif[kCGImagePropertyExifDateTimeOriginal] as? String == Fixtures.dateTimeOriginal)
  }
}
