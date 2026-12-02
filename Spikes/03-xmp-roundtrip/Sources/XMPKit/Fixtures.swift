import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Fixture versionate del cancello n°3 (AC-1) e il loro manifest.
//
// Lo schema di `MANIFEST.json`, `sha256Hex`, `manifestDigest`, `makeFixtures` e `verifyFixtures`
// sono copiati da `Spikes/02-fsevents-identity/Sources/ProbeKit/Fixtures.swift`, non importati, e
// adattati alle dieci fixture di questo banco: sei immagini generate e quattro sidecar scritti a
// mano.

// MARK: - Manifest delle fixture (`MANIFEST.json`)

/// Manifest delle fixture: SHA-256 e dimensione di ogni file versionato, ordinati per percorso.
public struct FixtureManifest: Codable, Sendable, Equatable {
  public struct Entry: Codable, Sendable, Equatable {
    /// Percorso relativo alla directory delle fixture (es. `foto.jpg`).
    public let path: String
    public let sha256: String
    public let size: Int64

    public init(path: String, sha256: String, size: Int64) {
      self.path = path
      self.sha256 = sha256
      self.size = size
    }
  }

  public let files: [Entry]

  public init(files: [Entry]) {
    self.files = files
  }
}

/// Errori di generazione e verifica delle fixture: ciascuno nomina il file coinvolto.
public enum FixtureError: Error, Equatable, CustomStringConvertible, LocalizedError {
  case missingManifest(path: String)
  case alreadyExists(path: String)
  case encodingFailed(path: String)
  case missingSidecar(path: String)
  case missingFile(path: String)
  case sizeMismatch(path: String, expected: Int64, found: Int64)
  case digestMismatch(path: String, expected: String, found: String)
  case unlistedFile(path: String)

  /// Il file nominato dall'errore, relativo alla directory delle fixture.
  public var path: String {
    switch self {
    case .missingManifest(let path), .alreadyExists(let path), .encodingFailed(let path),
      .missingSidecar(let path), .missingFile(let path), .unlistedFile(let path):
      path
    case .sizeMismatch(let path, _, _), .digestMismatch(let path, _, _):
      path
    }
  }

  public var description: String {
    switch self {
    case .missingManifest(let path):
      "manifest delle fixture assente: \(path)"
    case .alreadyExists(let path):
      "la fixture \(path) esiste già: per sovrascriverla serve --force"
    case .encodingFailed(let path):
      "codifica dell'immagine fallita per \(path)"
    case .missingSidecar(let path):
      "sidecar scritto a mano assente: \(path) va ripristinato dal repository, non si genera"
    case .missingFile(let path):
      "fixture divergente dal manifest: \(path) è assente"
    case .sizeMismatch(let path, let expected, let found):
      "fixture divergente dal manifest: \(path) ha dimensione \(found), attesa \(expected)"
    case .digestMismatch(let path, let expected, let found):
      "fixture divergente dal manifest: \(path) ha SHA-256 \(found), atteso \(expected)"
    case .unlistedFile(let path):
      "fixture divergente dal manifest: \(path) è presente ma non è nel manifest"
    }
  }

  public var errorDescription: String? { description }
}

// MARK: - Costanti delle fixture

/// Le dieci fixture del banco: sei immagini generate da `xmpbench make-fixtures` e quattro sidecar
/// scritti a mano e versionati.
public enum Fixtures {
  /// Un'immagine generata: nome, formato e colore pieno RGB.
  public struct Image: Sendable, Equatable {
    public let fileName: String
    /// Identificatore del tipo uniforme della codifica (`public.jpeg`, `public.heic`).
    public let typeIdentifier: String
    public let red: Int
    public let green: Int
    public let blue: Int
  }

  public static let manifestFileName = "MANIFEST.json"
  public static let imageWidth = 64
  public static let imageHeight = 48
  public static let quality = 0.8

  /// `foto.jpg` e `foto.heic`: stessa radice, formati diversi (AC-3, AC-4, AC-5).
  public static let fotoJPEG = "foto.jpg"
  public static let fotoHEIC = "foto.heic"
  /// `rosso.jpg`: il suo sidecar ha `xmp:Label="Red"` di terzi (AC-6, AC-7).
  public static let rossoImage = "rosso.jpg"
  public static let rossoSidecar = "rosso.jpg.xmp"
  /// `ignoti.jpg`: il suo sidecar ha campi sconosciuti all'app (AC-8, AC-10, AC-11).
  public static let ignotiImage = "ignoti.jpg"
  public static let ignotiSidecar = "ignoti.jpg.xmp"
  /// `estraneo.jpg`: il suo sidecar ha `<xmp:Label>Reject</xmp:Label>` come elemento (AC-7).
  public static let estraneoImage = "estraneo.jpg"
  public static let estraneoSidecar = "estraneo.jpg.xmp"
  /// `rotto.jpg`: il suo sidecar è troncato a metà di `rdf:Description` (AC-9).
  public static let rottoImage = "rotto.jpg"
  public static let rottoSidecar = "rotto.jpg.xmp"

  /// Le sei immagini generate, ciascuna con un colore diverso.
  public static let images: [Image] = [
    Image(
      fileName: fotoJPEG, typeIdentifier: UTType.jpeg.identifier, red: 40, green: 215, blue: 128),
    Image(
      fileName: fotoHEIC, typeIdentifier: UTType.heic.identifier, red: 40, green: 90, blue: 215),
    Image(
      fileName: rossoImage, typeIdentifier: UTType.jpeg.identifier, red: 215, green: 40, blue: 40),
    Image(
      fileName: ignotiImage, typeIdentifier: UTType.jpeg.identifier, red: 128, green: 128, blue: 40),
    Image(
      fileName: estraneoImage, typeIdentifier: UTType.jpeg.identifier, red: 40, green: 40, blue: 40),
    Image(
      fileName: rottoImage, typeIdentifier: UTType.jpeg.identifier, red: 200, green: 200, blue: 200),
  ]

  /// I quattro sidecar scritti a mano: `makeFixtures` non li tocca, ma pretende che esistano.
  public static let sidecars = [rossoSidecar, ignotiSidecar, estraneoSidecar, rottoSidecar]

  /// I dieci file del manifest, ordinati per percorso.
  public static var allFiles: [String] {
    (images.map(\.fileName) + sidecars).sorted()
  }

  /// SHA-256 esadecimale minuscolo.
  public static func sha256Hex(of data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  /// SHA-256 esadecimale minuscolo del contenuto di un file.
  public static func sha256Hex(ofFileAt url: URL) throws -> String {
    sha256Hex(of: try Data(contentsOf: url))
  }

  /// SHA-256 di `MANIFEST.json` in `directory`: è il `fixturesManifestDigest` della misura.
  public static func manifestDigest(at directory: URL = XMPPaths.fixtures) throws -> String {
    try sha256Hex(
      ofFileAt: directory.appending(path: manifestFileName, directoryHint: .notDirectory))
  }

  /// L'immagine 64×48 di colore pieno, codificata con ImageIO alla qualità delle fixture nel
  /// formato di `image`.
  static func imageData(_ image: Image) throws -> Data {
    let width = imageWidth
    let height = imageHeight
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw FixtureError.encodingFailed(path: image.fileName) }
    let components: [CGFloat] = [
      CGFloat(image.red) / 255, CGFloat(image.green) / 255, CGFloat(image.blue) / 255, 1,
    ]
    context.setFillColor(CGColor(colorSpace: colorSpace, components: components)!)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    guard let cgImage = context.makeImage() else {
      throw FixtureError.encodingFailed(path: image.fileName)
    }

    let data = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(
        data, image.typeIdentifier as CFString, 1, nil)
    else { throw FixtureError.encodingFailed(path: image.fileName) }
    let properties = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
    CGImageDestinationAddImage(destination, cgImage, properties)
    guard CGImageDestinationFinalize(destination) else {
      throw FixtureError.encodingFailed(path: image.fileName)
    }
    return data as Data
  }
}

// MARK: - Generazione e verifica

/// Genera le sei immagini in `directory` e scrive `MANIFEST.json` con tutti e dieci i file.
///
/// I quattro sidecar sono scritti a mano e versionati: la generazione non li tocca, ma fallisce
/// prima di scrivere qualunque file se uno manca.
///
/// - Parameter force: senza `force`, un'immagine o il manifest già presenti sono un errore e nessun
///   file viene scritto.
/// - Returns: il manifest scritto.
@discardableResult
public func makeFixtures(into directory: URL, force: Bool) throws -> FixtureManifest {
  let fileManager = FileManager.default
  for sidecar in Fixtures.sidecars {
    let url = directory.appending(path: sidecar, directoryHint: .notDirectory)
    guard fileManager.fileExists(atPath: url.fileSystemPath) else {
      throw FixtureError.missingSidecar(path: sidecar)
    }
  }

  // Tutto in memoria prima di scrivere: i file sono minuscoli, e un errore di codifica non lascia
  // fixture a metà.
  let outputs: [(path: String, data: Data)] = try Fixtures.images.map {
    ($0.fileName, try Fixtures.imageData($0))
  }

  if !force {
    for path in outputs.map(\.path) + [Fixtures.manifestFileName] {
      let url = directory.appending(path: path, directoryHint: .notDirectory)
      if fileManager.fileExists(atPath: url.fileSystemPath) {
        throw FixtureError.alreadyExists(path: path)
      }
    }
  }

  try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
  var entries: [FixtureManifest.Entry] = []
  for output in outputs {
    try output.data.write(
      to: directory.appending(path: output.path, directoryHint: .notDirectory), options: .atomic)
    entries.append(
      FixtureManifest.Entry(
        path: output.path, sha256: Fixtures.sha256Hex(of: output.data),
        size: Int64(output.data.count)))
  }
  for sidecar in Fixtures.sidecars {
    let data = try Data(
      contentsOf: directory.appending(path: sidecar, directoryHint: .notDirectory))
    entries.append(
      FixtureManifest.Entry(
        path: sidecar, sha256: Fixtures.sha256Hex(of: data), size: Int64(data.count)))
  }

  let manifest = FixtureManifest(files: entries.sorted { $0.path < $1.path })
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
  var manifestData = try encoder.encode(manifest)
  manifestData.append(Data("\n".utf8))
  try manifestData.write(
    to: directory.appending(path: Fixtures.manifestFileName, directoryHint: .notDirectory),
    options: .atomic)
  return manifest
}

/// Verifica che le fixture in `directory` coincidano con `MANIFEST.json`.
///
/// Ricalcola dimensione e SHA-256 di ogni file del manifest, nell'ordine del manifest, e lancia un
/// errore che nomina il primo file divergente. Poi verifica che `directory` non contenga voci
/// assenti dal manifest, file nascosti compresi: anche un `.DS_Store` cambierebbe ciò che il banco
/// copia nelle cartelle di lavoro.
///
/// - Returns: il manifest verificato.
@discardableResult
public func verifyFixtures(at directory: URL) throws -> FixtureManifest {
  let fileManager = FileManager.default
  let manifestURL = directory.appending(
    path: Fixtures.manifestFileName, directoryHint: .notDirectory)
  guard fileManager.fileExists(atPath: manifestURL.fileSystemPath) else {
    throw FixtureError.missingManifest(path: Fixtures.manifestFileName)
  }
  let manifest = try JSONDecoder().decode(
    FixtureManifest.self, from: Data(contentsOf: manifestURL))

  for entry in manifest.files {
    let url = directory.appending(path: entry.path, directoryHint: .notDirectory)
    guard fileManager.fileExists(atPath: url.fileSystemPath) else {
      throw FixtureError.missingFile(path: entry.path)
    }
    let data = try Data(contentsOf: url)
    guard Int64(data.count) == entry.size else {
      throw FixtureError.sizeMismatch(
        path: entry.path, expected: entry.size, found: Int64(data.count))
    }
    let digest = Fixtures.sha256Hex(of: data)
    guard digest == entry.sha256 else {
      throw FixtureError.digestMismatch(path: entry.path, expected: entry.sha256, found: digest)
    }
  }

  let listed = Set(manifest.files.map(\.path) + [Fixtures.manifestFileName])
  let present = try fileManager.subpathsOfDirectory(atPath: directory.fileSystemPath).sorted()
  if let unlisted = present.first(where: { !listed.contains($0) }) {
    throw FixtureError.unlistedFile(path: unlisted)
  }
  return manifest
}
