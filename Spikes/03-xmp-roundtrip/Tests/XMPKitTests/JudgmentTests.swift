import Foundation
import Testing

@testable import XMPKit

/// Una variante di AC-7: un sidecar costruito come byte da un modello letterale, senza passare
/// dallo scrittore del banco (`XMPPacket.set` e `serialized`).
struct ExternalLabelVariant: Sendable, CustomTestStringConvertible {
  enum Form: Sendable {
    case attribute(String)
    case element(String)
    case absent
  }

  let name: String
  let form: Form
  let rejected: Bool

  var testDescription: String { name }

  var data: Data {
    let label =
      switch form {
      case .attribute(let value): "\n    xmp:Label=\"\(value)\">"
      case .element(let value): ">\n   <xmp:Label>\(value)</xmp:Label>"
      case .absent: ">"
      }
    let text =
      "<?xpacket begin=\"\u{FEFF}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>\n"
      + "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\">\n"
      + " <rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">\n"
      + "  <rdf:Description rdf:about=\"\"\n"
      + "    xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\"\n"
      + "    xmp:Rating=\"3\"\(label)\n"
      + "  </rdf:Description>\n"
      + " </rdf:RDF>\n"
      + "</x:xmpmeta>\n"
      + "<?xpacket end=\"w\"?>"
    return Data(text.utf8)
  }

  static let all: [ExternalLabelVariant] = [
    ExternalLabelVariant(name: "Reject attributo", form: .attribute("Reject"), rejected: true),
    ExternalLabelVariant(name: "Reject elemento", form: .element("Reject"), rejected: true),
    ExternalLabelVariant(name: "reject", form: .attribute("reject"), rejected: false),
    ExternalLabelVariant(name: "spazio Reject", form: .attribute(" Reject"), rejected: false),
    ExternalLabelVariant(name: "Rifiuta", form: .attribute("Rifiuta"), rejected: false),
    ExternalLabelVariant(name: "vuoto", form: .attribute(""), rejected: false),
    ExternalLabelVariant(name: "assente", form: .absent, rejected: false),
  ]
}

@Suite("Giudizio, scarto ed etichetta di terzi")
struct JudgmentTests {
  private static let xmp = XMPNamespace.xmp

  /// Serializza e rianalizza: nessuno stato in memoria passa da un passo all'altro.
  private static func reparsed(_ packet: XMPPacket) throws -> XMPPacket {
    try XMPPacket(data: packet.serialized())
  }

  @Test("AC-5: lo scarto lascia il rating a 1, e toglierlo rimuove l'etichetta")
  func rejectIsIndependentOfRating() throws {
    var packet = XMPPacket.minimal(rating: nil)
    try JudgmentChange.setRating(1).apply(to: &packet)
    packet = try Self.reparsed(packet)
    #expect(Judgment.read(packet).rating == 1)

    try JudgmentChange.markReject.apply(to: &packet)
    packet = try Self.reparsed(packet)
    #expect(
      Judgment.read(packet)
        == Judgment(rating: 1, rejected: true, label: "Reject", labelBeforeReject: nil))

    try JudgmentChange.unmarkReject.apply(to: &packet)
    packet = try Self.reparsed(packet)
    #expect(
      Judgment.read(packet)
        == Judgment(rating: 1, rejected: false, label: nil, labelBeforeReject: nil))
    #expect(packet.value("Label", namespace: Self.xmp) == nil)
  }

  @Test("AC-6: l'etichetta Red di terzi si conserva nel sidecar e torna dopo una nuova analisi")
  func thirdPartyLabelSurvivesReparse() throws {
    var packet = try XMPPacket(data: try fixtureData(Fixtures.rossoSidecar))
    try JudgmentChange.markReject.apply(to: &packet)
    let marked = packet.serialized()

    let afterMark = try XMPPacket(data: marked)
    #expect(
      Judgment.read(afterMark)
        == Judgment(rating: 2, rejected: true, label: "Reject", labelBeforeReject: "Red"))

    var restored = afterMark
    try JudgmentChange.unmarkReject.apply(to: &restored)
    let final = try Self.reparsed(restored)
    #expect(
      Judgment.read(final)
        == Judgment(rating: 2, rejected: false, label: "Red", labelBeforeReject: nil))
    #expect(!String(decoding: final.serialized(), as: UTF8.self).contains("LabelBeforeReject"))
  }

  @Test("marcare due volte lo scarto non sovrascrive l'etichetta conservata")
  func markRejectTwiceKeepsSavedLabel() throws {
    var packet = try XMPPacket(data: try fixtureData(Fixtures.rossoSidecar))
    try JudgmentChange.markReject.apply(to: &packet)
    try JudgmentChange.markReject.apply(to: &packet)
    #expect(Judgment.read(packet).labelBeforeReject == "Red")
  }

  @Test("marcare lo scarto senza etichetta rimuove un campo privato residuo")
  func markRejectWithoutLabelDropsStaleSavedLabel() throws {
    var packet = XMPPacket.minimal(rating: 2)
    packet.set(
      Judgment.labelBeforeRejectProperty, namespace: XMPNamespace.imgsurfer, value: "Vecchia")
    try JudgmentChange.markReject.apply(to: &packet)
    try JudgmentChange.unmarkReject.apply(to: &packet)
    #expect(
      Judgment.read(packet)
        == Judgment(rating: 2, rejected: false, label: nil, labelBeforeReject: nil))
  }

  @Test("togliere lo scarto con l'etichetta già cambiata in Green lascia Green")
  func unmarkRejectKeepsLabelChangedByOthers() throws {
    var packet = try XMPPacket(data: try fixtureData(Fixtures.rossoSidecar))
    try JudgmentChange.markReject.apply(to: &packet)
    var changed = try Self.reparsed(packet)
    changed.set("Label", namespace: Self.xmp, value: "Green")

    try JudgmentChange.unmarkReject.apply(to: &changed)
    #expect(
      Judgment.read(try Self.reparsed(changed))
        == Judgment(rating: 2, rejected: false, label: "Green", labelBeforeReject: nil))
  }

  @Test("AC-7: solo Reject esatto vale da scartare", arguments: ExternalLabelVariant.all)
  func onlyExactRejectIsRejected(variant: ExternalLabelVariant) throws {
    let packet = try XMPPacket(data: variant.data)
    let judgment = Judgment.read(packet)
    #expect(judgment.rejected == variant.rejected)
    #expect(judgment.rating == 3)
  }

  @Test("AC-7: estraneo.jpg.xmp è scartata e rosso.jpg.xmp no")
  func externalFixturesAreReadExactly() throws {
    let estraneo = Judgment.read(try XMPPacket(data: try fixtureData(Fixtures.estraneoSidecar)))
    #expect(
      estraneo == Judgment(rating: 3, rejected: true, label: "Reject", labelBeforeReject: nil))
    let rosso = Judgment.read(try XMPPacket(data: try fixtureData(Fixtures.rossoSidecar)))
    #expect(rosso == Judgment(rating: 2, rejected: false, label: "Red", labelBeforeReject: nil))
  }

  @Test("un rating fuori da 0…5 è rifiutato e il pacchetto resta com'è", arguments: [6, -1])
  func outOfRangeRatingIsRejected(rating: Int) throws {
    var packet = try XMPPacket(data: try fixtureData(Fixtures.rossoSidecar))
    let before = packet.serialized()
    #expect(throws: JudgmentError.ratingOutOfRange(rating)) {
      try JudgmentChange.setRating(rating).apply(to: &packet)
    }
    #expect(packet.serialized() == before)
  }

  @Test("setRating cambia solo xmp:Rating, nella forma in cui si trova")
  func setRatingTouchesOnlyRating() throws {
    var packet = try XMPPacket(data: try fixtureData(Fixtures.ignotiSidecar))
    try JudgmentChange.setRating(4).apply(to: &packet)
    #expect(packet.value("Rating", namespace: Self.xmp) == "4")
    #expect(packet.value("CreatorTool", namespace: Self.xmp) == "Strumento generico 1.0")
    #expect(packet.value("MetadataDate", namespace: Self.xmp) == nil)
    #expect(String(decoding: packet.serialized(), as: UTF8.self).contains("xmp:Rating=\"4\""))
  }

  @Test("judgmentFieldsEqual guarda solo Rating, Label e LabelBeforeReject")
  func judgmentFieldsEqualIgnoresOtherFields() throws {
    let original = try XMPPacket(data: try fixtureData(Fixtures.ignotiSidecar))

    var otherField = original
    otherField.set("CreatorTool", namespace: Self.xmp, value: "Altro strumento")
    otherField.set("Mark", namespace: XMPNamespace.simw, value: "x")
    #expect(judgmentFieldsEqual(original, otherField))

    var rating = original
    try JudgmentChange.setRating(5).apply(to: &rating)
    #expect(!judgmentFieldsEqual(original, rating))

    var label = original
    label.set("Label", namespace: Self.xmp, value: "Green")
    #expect(!judgmentFieldsEqual(original, label))

    var saved = original
    saved.set(Judgment.labelBeforeRejectProperty, namespace: XMPNamespace.imgsurfer, value: "Red")
    #expect(!judgmentFieldsEqual(original, saved))
  }
}
