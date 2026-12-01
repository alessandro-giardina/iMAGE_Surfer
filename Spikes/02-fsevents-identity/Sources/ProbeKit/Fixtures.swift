import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Manifest delle fixture (`MANIFEST.json`)

/// Manifest delle fixture: SHA-256 e dimensione di ogni file versionato, ordinati per percorso.
public struct FixtureManifest: Codable, Sendable, Equatable {
  public struct Entry: Codable, Sendable, Equatable {
    /// Percorso relativo alla directory delle fixture (es. `IMG_0001.jpg`).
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
  case missingFile(path: String)
  case sizeMismatch(path: String, expected: Int64, found: Int64)
  case digestMismatch(path: String, expected: String, found: String)
  case unlistedFile(path: String)

  /// Il file nominato dall'errore, relativo alla directory delle fixture.
  public var path: String {
    switch self {
    case .missingManifest(let path), .alreadyExists(let path), .encodingFailed(let path),
      .missingFile(let path), .unlistedFile(let path):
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
      "codifica JPEG fallita per \(path)"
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

/// La coppia versionata della fixture: `IMG_0001.jpg` e il suo sidecar `IMG_0001.xmp`.
///
/// La convenzione del sidecar `<radice>.xmp` è una scelta della sola fixture: la decisione sul nome
/// appartiene al cancello n°3, e nessun esito di questo cancello ne dipende.
public enum Fixtures {
  public static let manifestFileName = "MANIFEST.json"
  /// Radice della coppia, senza estensione.
  public static let stem = "IMG_0001"
  public static let imageExtension = "jpg"
  public static let sidecarExtension = "xmp"
  public static let imageFileName = "\(stem).\(imageExtension)"
  public static let sidecarFileName = "\(stem).\(sidecarExtension)"
  public static let imageWidth = 64
  public static let imageHeight = 48
  public static let jpegQuality = 0.8
  /// Colore pieno dell'immagine, RGB.
  public static let color = (red: 40, green: 215, blue: 128)
  /// `DateTimeOriginal` EXIF di ogni JPEG del banco, fixture e file di rumore.
  public static let dateTimeOriginal = "2026:08:24 10:00:00"
  /// `xmp:Rating` del sidecar.
  public static let rating = 3

  /// SHA-256 esadecimale minuscolo.
  public static func sha256Hex(of data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  /// SHA-256 esadecimale minuscolo del contenuto di un file.
  public static func sha256Hex(ofFileAt url: URL) throws -> String {
    sha256Hex(of: try Data(contentsOf: url))
  }

  /// SHA-256 di `MANIFEST.json` in `directory`: è il `fixturesDigest` della misura.
  public static func manifestDigest(at directory: URL = ProbePaths.fixtures) throws -> String {
    try sha256Hex(
      ofFileAt: directory.appending(path: manifestFileName, directoryHint: .notDirectory))
  }

  /// JPEG 64×48 di colore pieno, codificato con ImageIO alla qualità della fixture e con
  /// `DateTimeOriginal` EXIF.
  static func imageData() throws -> Data {
    let width = imageWidth
    let height = imageHeight
    let fill = color
    return try encodeJPEG(
      width: width, height: height, quality: jpegQuality, path: imageFileName
    ) { context in
      let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
      let components: [CGFloat] = [
        CGFloat(fill.red) / 255, CGFloat(fill.green) / 255, CGFloat(fill.blue) / 255, 1,
      ]
      context.setFillColor(CGColor(colorSpace: colorSpace, components: components)!)
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
  }

  /// Sidecar XMP minimo con `xmp:Rating` della fixture.
  static func sidecarData() -> Data {
    let xml = """
      <x:xmpmeta xmlns:x="adobe:ns:meta/">
        <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/">
            <xmp:Rating>\(rating)</xmp:Rating>
          </rdf:Description>
        </rdf:RDF>
      </x:xmpmeta>

      """
    return Data(xml.utf8)
  }

  /// Codifica in JPEG un'immagine RGB disegnata da `draw`, con `DateTimeOriginal` EXIF.
  ///
  /// - Parameter path: il file nominato da un eventuale errore di codifica.
  static func encodeJPEG(
    width: Int, height: Int, quality: Double, path: String, draw: (CGContext) -> Void
  ) throws -> Data {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw FixtureError.encodingFailed(path: path) }
    draw(context)
    guard let image = context.makeImage() else { throw FixtureError.encodingFailed(path: path) }

    let data = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(
        data, UTType.jpeg.identifier as CFString, 1, nil)
    else { throw FixtureError.encodingFailed(path: path) }
    let exif = [kCGImagePropertyExifDateTimeOriginal: dateTimeOriginal] as CFDictionary
    let properties =
      [
        kCGImageDestinationLossyCompressionQuality: quality,
        kCGImagePropertyExifDictionary: exif,
      ] as CFDictionary
    CGImageDestinationAddImage(destination, image, properties)
    guard CGImageDestinationFinalize(destination) else {
      throw FixtureError.encodingFailed(path: path)
    }
    return data as Data
  }
}

// MARK: - Generazione e verifica

/// Genera `IMG_0001.jpg`, `IMG_0001.xmp` e `MANIFEST.json` in `directory`.
///
/// - Parameter force: senza `force`, un file da generare già presente è un errore e nessun file
///   viene scritto.
/// - Returns: il manifest scritto.
@discardableResult
public func makeFixtures(into directory: URL, force: Bool) throws -> FixtureManifest {
  let fileManager = FileManager.default
  // Tutto in memoria prima di scrivere: i file sono minuscoli, e un errore di codifica non lascia
  // fixture a metà.
  let outputs: [(path: String, data: Data)] = [
    (Fixtures.imageFileName, try Fixtures.imageData()),
    (Fixtures.sidecarFileName, Fixtures.sidecarData()),
  ]

  if !force {
    for path in outputs.map(\.path) + [Fixtures.manifestFileName] {
      let url = directory.appending(path: path, directoryHint: .notDirectory)
      if fileManager.fileExists(atPath: url.path(percentEncoded: false)) {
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
/// copia sui volumi.
///
/// - Returns: il manifest verificato.
@discardableResult
public func verifyFixtures(at directory: URL) throws -> FixtureManifest {
  let fileManager = FileManager.default
  let manifestURL = directory.appending(
    path: Fixtures.manifestFileName, directoryHint: .notDirectory)
  guard fileManager.fileExists(atPath: manifestURL.path(percentEncoded: false)) else {
    throw FixtureError.missingManifest(path: Fixtures.manifestFileName)
  }
  let manifest = try JSONDecoder().decode(
    FixtureManifest.self, from: Data(contentsOf: manifestURL))

  for entry in manifest.files {
    let url = directory.appending(path: entry.path, directoryHint: .notDirectory)
    guard fileManager.fileExists(atPath: url.path(percentEncoded: false)) else {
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
  let present = try fileManager.subpathsOfDirectory(atPath: directory.path(percentEncoded: false))
    .sorted()
  if let unlisted = present.first(where: { !listed.contains($0) }) {
    throw FixtureError.unlistedFile(path: unlisted)
  }
  return manifest
}

// MARK: - JPEG di rumore (non versionati)

/// Generatore SplitMix64: deterministico, a partire dal solo `seed`.
struct SplitMix64 {
  private var state: UInt64

  init(seed: UInt64) {
    state = seed
  }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var value = state
    value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
    value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
    return value ^ (value >> 31)
  }
}

/// Scrive in `url` un JPEG di rumore deterministico, generato con SplitMix64 da `seed`, con lo
/// stesso `DateTimeOriginal` EXIF della fixture. Lo stesso `seed` dà gli stessi pixel.
///
/// Serve alle prove sui file non materializzati, che hanno bisogno di file da circa 1 MB e non
/// comprimibili; questi file si generano al momento e **non** si versionano.
///
/// - Returns: la dimensione del file scritto, in byte.
@discardableResult
public func makeNoiseJPEG(
  at url: URL, width: Int, height: Int, quality: Double, seed: UInt64
) throws -> Int64 {
  let data = try Fixtures.encodeJPEG(
    width: width, height: height, quality: quality, path: url.lastPathComponent
  ) { context in
    guard let pixels = context.data else { return }
    let count = context.bytesPerRow * context.height
    let bytes = pixels.bindMemory(to: UInt8.self, capacity: count)
    var generator = SplitMix64(seed: seed)
    var offset = 0
    while offset < count {
      var word = generator.next()
      for _ in 0..<min(8, count - offset) {
        bytes[offset] = UInt8(truncatingIfNeeded: word)
        word >>= 8
        offset += 1
      }
    }
  }
  try data.write(to: url, options: .atomic)
  return Int64(data.count)
}
