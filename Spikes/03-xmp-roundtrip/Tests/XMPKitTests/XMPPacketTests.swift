import Foundation
import Testing

@testable import XMPKit

@Suite("Pacchetto XMP conservativo")
struct XMPPacketTests {
  private static let xpacketBegin = "<?xpacket begin=\"\u{FEFF}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>"

  private static func text(_ data: Data) -> String {
    String(decoding: data, as: UTF8.self)
  }

  @Test(
    "ignoti.jpg.xmp serializzato senza modifiche non ha la dichiarazione e ha lo stesso riempimento"
  )
  func unchangedPacketKeepsBoundaries() throws {
    let source = try fixtureData(Fixtures.ignotiSidecar)
    let packet = try XMPPacket(data: source)
    #expect(!packet.hasXMLDeclaration)
    let padding = try #require(packet.padding)
    #expect(padding.count > 100)

    let output = Self.text(packet.serialized())
    #expect(!output.hasPrefix("<?xml"))
    #expect(output.hasPrefix(Self.xpacketBegin))
    #expect(output.hasSuffix("</x:xmpmeta>" + padding + "<?xpacket end=\"w\"?>"))
    #expect(try XMPPacket(data: packet.serialized()).padding == padding)
  }

  @Test("la dichiarazione XML di un sorgente che l'aveva resta")
  func declarationKeptWhenPresentInSource() throws {
    let source =
      "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
      + Self.text(try fixtureData(Fixtures.rossoSidecar))
    let packet = try XMPPacket(data: Data(source.utf8))
    #expect(packet.hasXMLDeclaration)
    #expect(Self.text(packet.serialized()).hasPrefix("<?xml"))
  }

  @Test("rotto.jpg.xmp è rifiutato con un motivo leggibile (AC-9)")
  func malformedSidecarIsRejectedWithReason() throws {
    let data = try fixtureData(Fixtures.rottoSidecar)
    do {
      _ = try XMPPacket(data: data)
      Issue.record("rotto.jpg.xmp è stato analizzato")
    } catch {
      #expect(!error.reason.isEmpty)
      #expect(error.description == error.reason)
    }
  }

  @Test(
    "un XML ben formato senza rdf:RDF o senza rdf:Description è rifiutato",
    arguments: [
      "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"/>",
      "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"\(XMPNamespace.rdf)\"/></x:xmpmeta>",
    ])
  func wellFormedButNotXMPIsRejected(source: String) {
    do {
      _ = try XMPPacket(data: Data(source.utf8))
      Issue.record("analizzato: \(source)")
    } catch {
      #expect(!error.reason.isEmpty)
    }
  }

  @Test("set di un attributo esistente lo lascia attributo")
  func setKeepsAttributeForm() throws {
    var packet = try XMPPacket(data: try fixtureData(Fixtures.rossoSidecar))
    packet.set("Label", namespace: XMPNamespace.xmp, value: "Blue")
    let output = Self.text(packet.serialized())
    #expect(output.contains("xmp:Label=\"Blue\""))
    #expect(!output.contains("<xmp:Label"))
    #expect(
      try XMPPacket(data: packet.serialized()).value("Label", namespace: XMPNamespace.xmp) == "Blue"
    )
  }

  @Test("set di un elemento esistente lo lascia elemento")
  func setKeepsElementForm() throws {
    var packet = try XMPPacket(data: try fixtureData(Fixtures.estraneoSidecar))
    packet.set("Label", namespace: XMPNamespace.xmp, value: "Green")
    let output = Self.text(packet.serialized())
    #expect(output.contains("<xmp:Label>Green</xmp:Label>"))
    #expect(!output.contains("xmp:Label="))
  }

  @Test("set di una proprietà assente aggiunge un attributo e, se manca, la dichiarazione")
  func setAbsentPropertyAddsAttribute() throws {
    var packet = try XMPPacket(data: try fixtureData(Fixtures.ignotiSidecar))
    packet.set("Label", namespace: XMPNamespace.xmp, value: "Red")
    packet.set("Mark", namespace: XMPNamespace.simw, value: "cella#1")
    let output = Self.text(packet.serialized())
    #expect(output.contains("xmp:Label='Red'"))
    #expect(output.contains("xmlns:simw='\(XMPNamespace.simw)'"))
    #expect(output.contains("simw:Mark='cella#1'"))

    let reread = try XMPPacket(data: packet.serialized())
    #expect(reread.value("Label", namespace: XMPNamespace.xmp) == "Red")
    #expect(reread.value("Mark", namespace: XMPNamespace.simw) == "cella#1")
    let first = try #require(reread.descriptionElements.first)
    #expect(first.attribute(forLocalName: "Mark", uri: XMPNamespace.simw) != nil)
  }

  @Test("remove toglie attributi ed elementi, e la lettura dà nil")
  func removeDropsAttributeAndElement() throws {
    var rosso = try XMPPacket(data: try fixtureData(Fixtures.rossoSidecar))
    rosso.remove("Label", namespace: XMPNamespace.xmp)
    #expect(rosso.value("Label", namespace: XMPNamespace.xmp) == nil)
    #expect(!Self.text(rosso.serialized()).contains("Label"))

    var estraneo = try XMPPacket(data: try fixtureData(Fixtures.estraneoSidecar))
    estraneo.remove("Label", namespace: XMPNamespace.xmp)
    #expect(estraneo.value("Label", namespace: XMPNamespace.xmp) == nil)
    let output = Self.text(estraneo.serialized())
    #expect(!output.contains("Label"))
    #expect(!output.contains("\n   \n"))
  }

  @Test("value legge attributo ed elemento su qualunque rdf:Description")
  func valueReadsAttributesAndElements() throws {
    let ignoti = try XMPPacket(data: try fixtureData(Fixtures.ignotiSidecar))
    #expect(ignoti.value("Rating", namespace: XMPNamespace.xmp) == "2")
    #expect(ignoti.value("Valore", namespace: "http://example.com/ns/altro/1.0/") == "42")
    #expect(ignoti.value("Label", namespace: XMPNamespace.xmp) == nil)
    let estraneo = try XMPPacket(data: try fixtureData(Fixtures.estraneoSidecar))
    #expect(estraneo.value("Label", namespace: XMPNamespace.xmp) == "Reject")
  }

  @Test("minimal(rating: 3) si rilegge con rating 3, ha 2048 spazi di riempimento e i due xpacket")
  func minimalPacketRoundTrips() throws {
    let data = XMPPacket.minimal(rating: 3).serialized()
    let output = Self.text(data)
    #expect(output.hasPrefix(Self.xpacketBegin))
    #expect(output.hasSuffix("<?xpacket end=\"w\"?>"))
    let reread = try XMPPacket(data: data)
    #expect(reread.value("Rating", namespace: XMPNamespace.xmp) == "3")
    let padding = try #require(reread.padding)
    #expect(padding.filter { $0 == " " }.count == XMPPacket.minimalPaddingSpaces)
    #expect(
      padding.split(separator: "\n").allSatisfy {
        $0.count <= XMPPacket.minimalPaddingLineLength
      })

    let unrated = try XMPPacket(data: XMPPacket.minimal(rating: nil).serialized())
    #expect(unrated.value("Rating", namespace: XMPNamespace.xmp) == nil)
  }

  @Test("un pacchetto copiato è indipendente dall'originale")
  func packetHasValueSemantics() throws {
    let original = try XMPPacket(data: try fixtureData(Fixtures.rossoSidecar))
    var copy = original
    copy.set("Rating", namespace: XMPNamespace.xmp, value: "5")
    #expect(original.value("Rating", namespace: XMPNamespace.xmp) == "2")
    #expect(copy.value("Rating", namespace: XMPNamespace.xmp) == "5")
  }
}
