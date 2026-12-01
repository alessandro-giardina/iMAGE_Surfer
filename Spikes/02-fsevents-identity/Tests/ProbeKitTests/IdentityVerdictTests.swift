import Foundation
import Testing

@testable import ProbeKit

@Suite("Verdetti delle primitive di identità")
struct IdentityVerdictTests {
  static let expected = URL(filePath: "/private/tmp/spike02/id-1-r.jpg")
  static let digest = String(repeating: "a", count: 64)

  /// Un campione con ogni primitiva presente.
  static func full(
    resource: String = "R1", fileId: UInt64 = 10, documentId: Int = 20, volume: String = "V1"
  ) -> IdentitySample {
    IdentitySample(
      path: "/private/tmp/spike02/id-1.jpg", resourceId: NSString(string: resource),
      fileId: fileId, documentId: documentId, volumeUUID: volume, sha256: digest)
  }

  static func verdict(
    _ primitive: Primitive, _ before: IdentitySample, _ after: IdentitySample,
    bookmark: BookmarkResolution? = nil
  ) -> IdentityVerdict {
    IdentityVerdict.evaluate(
      primitive: primitive, before: before, after: after, expectedURL: expected,
      resolvedBookmark: bookmark)
  }

  @Test(
    "ogni primitiva a valore sopravvive se il valore è uguale",
    arguments: [Primitive.resourceId, .fileId, .documentId, .volumeUuid])
  func survivesOnEqualValue(primitive: Primitive) {
    let result = Self.verdict(primitive, Self.full(), Self.full())
    #expect(result == IdentityVerdict(outcome: .sopravvive))
  }

  @Test("l'identificatore di risorsa si confronta con isEqual, non per identità dell'oggetto")
  func resourceIdUsesIsEqual() {
    let before = Self.full(resource: "stesso")
    let after = Self.full(resource: String(["s", "t", "e", "s", "s", "o"]))
    #expect(Self.verdict(.resourceId, before, after).outcome == .sopravvive)
  }

  @Test("ogni primitiva a valore è persa se il valore cambia, con il motivo")
  func lostOnDifferentValue() {
    let before = Self.full()
    let after = Self.full(resource: "R2", fileId: 11, documentId: 21, volume: "V2")
    for primitive in [Primitive.resourceId, .fileId, .documentId, .volumeUuid] {
      let result = Self.verdict(primitive, before, after)
      #expect(result.outcome == .perso, "\(primitive)")
      #expect(result.reason?.hasPrefix("valore diverso: ") == true, "\(primitive)")
    }
    #expect(Self.verdict(.fileId, before, after).reason == "valore diverso: 10 → 11")
  }

  @Test("ogni primitiva a valore è persa se dopo è nulla")
  func lostWhenNilAfter() {
    let after = IdentitySample(path: Self.expected.fileSystemPath)
    for primitive in [Primitive.resourceId, .fileId, .documentId, .volumeUuid] {
      let result = Self.verdict(primitive, Self.full(), after)
      #expect(result.outcome == .perso, "\(primitive)")
      #expect(result.reason?.hasSuffix("→ n/d") == true, "\(primitive)")
    }
  }

  @Test("una primitiva nulla prima è non-disponibile, anche se dopo non è nulla")
  func nilBeforeIsUnavailable() {
    let before = IdentitySample(path: "/private/tmp/spike02/id-1.jpg", sha256: Self.digest)
    let after = Self.full()
    for primitive in [Primitive.resourceId, .fileId, .documentId, .volumeUuid] {
      let result = Self.verdict(primitive, before, after)
      #expect(result.outcome == .nonDisponibile, "\(primitive)")
      #expect(result.reason == "\(primitive.rawValue) nullo prima dello scenario")
    }
    let bookmark = Self.verdict(
      .bookmark, before, after, bookmark: .unavailable("bookmark non creato"))
    #expect(bookmark == IdentityVerdict(outcome: .nonDisponibile, reason: "bookmark non creato"))
    #expect(Self.verdict(.bookmark, before, after).outcome == .nonDisponibile)
  }

  @Test("il bookmark sopravvive se risolve al percorso atteso con il digest di prima")
  func bookmarkSurvives() {
    let result = Self.verdict(
      .bookmark, Self.full(), Self.full(),
      bookmark: .resolved(path: Self.expected.fileSystemPath, sha256: Self.digest))
    #expect(result == IdentityVerdict(outcome: .sopravvive))
  }

  @Test("il bookmark risolto a un percorso diverso è perso")
  func bookmarkDifferentPathIsLost() {
    let result = Self.verdict(
      .bookmark, Self.full(), Self.full(),
      bookmark: .resolved(path: "/private/tmp/spike02/altro.jpg", sha256: Self.digest))
    #expect(result.outcome == .perso)
    #expect(result.reason?.hasPrefix("percorso diverso: ") == true)
  }

  @Test("il bookmark al percorso atteso ma con un contenuto diverso è perso")
  func bookmarkDifferentDigestIsLost() {
    let result = Self.verdict(
      .bookmark, Self.full(), Self.full(),
      bookmark: .resolved(path: Self.expected.fileSystemPath, sha256: "b"))
    #expect(result.outcome == .perso)
    #expect(result.reason?.hasPrefix("contenuto diverso: ") == true)
  }

  @Test("il bookmark che non si risolve è perso, con l'errore")
  func bookmarkResolutionFailureIsLost() {
    let result = Self.verdict(
      .bookmark, Self.full(), Self.full(), bookmark: .failed("file inesistente"))
    #expect(
      result == IdentityVerdict(outcome: .perso, reason: "risoluzione fallita: file inesistente"))
  }

  @Test("un bookmark reale, dopo lo spostamento, risolve al nuovo percorso e non al vecchio")
  func realBookmarkFollowsMove() throws {
    let directory = try fixtureCopy()
    defer { try? FileManager.default.removeItem(at: directory) }
    let original = directory.appending(path: Fixtures.imageFileName)
    let moved = directory.appending(path: "spostata.jpg")
    let before = IdentitySample.capture(original)
    let bookmark = try IdentitySample.bookmark(for: original)
    try FileManager.default.moveItem(at: original, to: moved)
    let resolution = IdentitySample.resolve(bookmark: bookmark)
    let after = IdentitySample.capture(moved)

    let atNewPath = IdentityVerdict.evaluate(
      primitive: .bookmark, before: before, after: after, expectedURL: moved,
      resolvedBookmark: resolution)
    let atOldPath = IdentityVerdict.evaluate(
      primitive: .bookmark, before: before, after: after, expectedURL: original,
      resolvedBookmark: resolution)

    #expect(atNewPath.outcome == .sopravvive)
    #expect(atOldPath.outcome == .perso)
    #expect(atOldPath.reason?.hasPrefix("percorso diverso: ") == true)
  }

  @Test("la copia di M05 è distinta se ogni identificatore è nullo oppure diverso")
  func copyDistinctness() {
    let original = Self.full()
    #expect(
      MatrixTrials.distinctFromOriginal(
        original: original, copy: Self.full(resource: "R2", fileId: 11, documentId: 21)))
    #expect(
      MatrixTrials.distinctFromOriginal(
        original: original, copy: IdentitySample(path: "/private/tmp/spike02/copia.jpg")))
    #expect(
      !MatrixTrials.distinctFromOriginal(
        original: original, copy: Self.full(resource: "R2", fileId: 10, documentId: 21)))
  }
}
