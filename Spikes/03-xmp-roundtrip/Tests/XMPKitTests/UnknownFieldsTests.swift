import Foundation
import Testing

@testable import XMPKit

@Suite("Inventario dei campi sconosciuti (AC-8)")
struct UnknownFieldsTests {
  private static let expectedKeys: Set<String> = [
    "x:xmptk", "commento#1", "xmp:CreatorTool", "photoshop:DateCreated", "dc:subject", "dc:title",
    "sconosciuto:Struttura", "altro:Valore@2", "xpacket-inizio", "xpacket-fine", "riempimento",
    "dichiarazione-xml",
  ]

  private static let dc = "http://purl.org/dc/elements/1.1/"

  @Test("l'inventario di ignoti.jpg.xmp ha esattamente le 12 chiavi attese")
  func ignotiInventoryHasExpectedKeys() throws {
    let source = try fixtureData(Fixtures.ignotiSidecar)
    let inventory = try UnknownFields.inventory(source)
    #expect(Set(inventory.keys) == Self.expectedKeys)
    #expect(inventory.count == 12)

    #expect(inventory["x:xmptk"] == "Strumento generico 1.0")
    #expect(inventory["commento#1"] == "<!-- commento scritto da un altro strumento -->")
    #expect(inventory["xmp:CreatorTool"] == "Strumento generico 1.0")
    #expect(inventory["photoshop:DateCreated"] == "2026-08-24T10:00:00")
    #expect(inventory["altro:Valore@2"] == "42")
    #expect(inventory["dc:subject"]?.contains("<rdf:li>tramonto</rdf:li>") == true)
    #expect(inventory["sconosciuto:Struttura"]?.contains("rdf:parseType=\"Resource\"") == true)
    #expect(inventory["xpacket-fine"] == "<?xpacket end=\"w\"?>")
    #expect(inventory["dichiarazione-xml"] == "assente")
    let padding = try #require(try XMPPacket(data: source).padding)
    #expect(inventory["riempimento"] == String(padding.count))
  }

  @Test("dopo setRating(4) e la serializzazione l'inventario è uguale all'originale")
  func ratingRewritePreservesInventory() throws {
    let source = try fixtureData(Fixtures.ignotiSidecar)
    var packet = try XMPPacket(data: source)
    try JudgmentChange.setRating(4).apply(to: &packet)
    let rewritten = packet.serialized()
    #expect(rewritten != source)
    #expect(try UnknownFields.inventory(rewritten) == UnknownFields.inventory(source))
  }

  @Test("lo scarto del banco e il marchio dello scrittore simulato non cambiano l'inventario")
  func ownedFieldsDoNotChangeInventory() throws {
    let source = try fixtureData(Fixtures.ignotiSidecar)
    var packet = try XMPPacket(data: source)
    packet.set("Label", namespace: XMPNamespace.xmp, value: "Red")
    try JudgmentChange.markReject.apply(to: &packet)
    packet.set("Mark", namespace: XMPNamespace.simw, value: "cella#1")
    let rewritten = packet.serialized()
    #expect(String(decoding: rewritten, as: UTF8.self).contains("imgsurfer:LabelBeforeReject"))
    #expect(try UnknownFields.inventory(rewritten) == UnknownFields.inventory(source))
  }

  @Test("controllo negativo: togliere dc:subject cambia l'inventario su quella chiave")
  func removingUnknownFieldChangesInventory() throws {
    let source = try fixtureData(Fixtures.ignotiSidecar)
    var packet = try XMPPacket(data: source)
    packet.remove("subject", namespace: Self.dc)
    let original = try UnknownFields.inventory(source)
    let altered = try UnknownFields.inventory(packet.serialized())

    #expect(original["dc:subject"] != nil)
    #expect(altered["dc:subject"] == nil)
    #expect(altered != original)
    let differing = Set(original.keys).union(altered.keys).filter { original[$0] != altered[$0] }
    #expect(differing == ["dc:subject"])
  }

  @Test("controllo negativo: cambiare un valore dentro dc:subject cambia la sua forma canonica")
  func changingNestedValueChangesInventory() throws {
    let source = String(decoding: try fixtureData(Fixtures.ignotiSidecar), as: UTF8.self)
    let altered = source.replacingOccurrences(
      of: "<rdf:li>tramonto</rdf:li>", with: "<rdf:li>alba</rdf:li>")
    #expect(altered != source)
    let original = try UnknownFields.inventory(Data(source.utf8))
    let changed = try UnknownFields.inventory(Data(altered.utf8))
    let differing = Set(original.keys).union(changed.keys).filter { original[$0] != changed[$0] }
    #expect(differing == ["dc:subject"])
  }

  @Test("un sidecar malformato non ha inventario")
  func malformedSidecarHasNoInventory() throws {
    let data = try fixtureData(Fixtures.rottoSidecar)
    #expect(throws: XMPParseError.self) {
      _ = try UnknownFields.inventory(data)
    }
  }
}
