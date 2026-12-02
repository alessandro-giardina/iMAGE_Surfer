import Foundation
import Testing

@testable import XMPKit

/// I documenti pubblicati accanto alla misura non contengono dati personali: nessun indirizzo
/// e-mail e nessun percorso `/Users/<nome>` con il nome utente della macchina.
///
/// `emailAddresses` è copiato da
/// `Spikes/02-fsevents-identity/Tests/ProbeKitTests/ResultTraceabilityTests.swift`, non importato;
/// `userPathFindings` è aggiunto qui.
@Suite("Nessun dato personale nei documenti pubblicati")
struct RedactionTests {
  /// I documenti pubblicati accanto alla misura.
  static let publishedDocuments = ["RESULT.md", "SINTESI.md", "PROCEDURE.md"]

  /// Gli indirizzi e-mail in `text`.
  static func emailAddresses(_ text: String) -> [String] {
    text.matches(of: /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/).map { String($0.0) }
  }

  /// I percorsi `/Users/<userName>` in `text`, dove il nome è seguito da `/`, da uno spazio, da
  /// un segno di interpunzione o dalla fine del testo.
  static func userPathFindings(_ text: String, userName: String) -> [String] {
    text.matches(of: /\/Users\/([^\/\s`"'()\[\]<>]+)/)
      .filter { String($0.1) == userName }
      .map { "percorso con il nome utente della macchina: \(String($0.0))" }
  }

  /// I testi da controllare: i tre documenti e il JSON di `measurements/`.
  static func publishedTexts() throws -> [(name: String, text: String)] {
    var texts: [(String, String)] = []
    for name in publishedDocuments {
      let url = XMPPaths.packageRoot.appending(path: name, directoryHint: .notDirectory)
      texts.append((name, try String(contentsOf: url, encoding: .utf8)))
    }
    let measurements = try FileManager.default.contentsOfDirectory(
      atPath: XMPPaths.measurements.fileSystemPath
    ).filter { $0.hasSuffix(".json") }
    for name in measurements {
      let url = XMPPaths.measurements.appending(path: name, directoryHint: .notDirectory)
      texts.append(("measurements/\(name)", try String(contentsOf: url, encoding: .utf8)))
    }
    return texts
  }

  @Test("RESULT.md, SINTESI.md, PROCEDURE.md e la misura non contengono un indirizzo e-mail")
  func noEmailAddresses() throws {
    let texts = try Self.publishedTexts()
    #expect(texts.count == Self.publishedDocuments.count + 1)
    for (name, text) in texts {
      #expect(Self.emailAddresses(text) == [], "\(name)")
    }
  }

  @Test("Nessun documento pubblicato contiene /Users/<nome utente della macchina>")
  func noUserPaths() throws {
    let userName = NSUserName()
    try #require(!userName.isEmpty)
    for (name, text) in try Self.publishedTexts() {
      #expect(Self.userPathFindings(text, userName: userName) == [], "\(name)")
    }
  }

  @Test("Controllo: un indirizzo e-mail è rilevato, una chiave come `altro:Valore@2` no")
  func emailDetectorCanFail() throws {
    let result = try String(
      contentsOf: XMPPaths.packageRoot.appending(path: "RESULT.md", directoryHint: .notDirectory),
      encoding: .utf8)
    #expect(Self.emailAddresses(result + "\nAutore: nome.cognome@example.com\n").count == 1)
    #expect(Self.emailAddresses("| `altro:Valore@2` | 20 | 20/20 |") == [])
  }

  @Test("Controllo: il nome utente in un percorso è rilevato, un segnaposto o un altro nome no")
  func userPathDetectorCanFail() {
    let userName = NSUserName()
    let paths = [
      "`/Users/\(userName)/iMAGE_Surfer/Spikes`",
      "cd /Users/\(userName)",
      "(/Users/\(userName)/)",
    ]
    for path in paths {
      #expect(Self.userPathFindings(path, userName: userName).count == 1, "\(path)")
    }
    #expect(Self.userPathFindings("/Users/<nome>/iMAGE_Surfer", userName: userName) == [])
    #expect(Self.userPathFindings("/Users/\(userName)x/a", userName: userName) == [])
    #expect(Self.userPathFindings("Spikes/03-xmp-roundtrip/.data", userName: userName) == [])
  }
}
