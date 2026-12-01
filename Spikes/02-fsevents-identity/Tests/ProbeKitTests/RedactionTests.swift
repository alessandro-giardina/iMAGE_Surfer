import Foundation
import Testing

@testable import ProbeKit

/// La prima misura reale conteneva l'indirizzo dell'account di Google Drive nei percorsi della
/// radice e nei motivi dei verdetti: la misura versionata non deve contenerlo.
@Suite("Account di Google Drive tolto dalla misura")
struct RedactionTests {
  @Test("Ogni percorso GoogleDrive-<indirizzo> diventa GoogleDrive-<account>")
  func accountIsRedacted() throws {
    let json = #"""
      {"root" : "\/Users\/u\/Library\/CloudStorage\/GoogleDrive-nome@example.com\/My Drive\/x",
       "reason" : "percorso diverso: /Users/u/Library/CloudStorage/GoogleDrive-nome@example.com/My Drive/a, atteso /Users/u/Library/CloudStorage/GoogleDrive-nome@example.com/My Drive/b"}
      """#
    let redacted = String(decoding: Combine.redactingAccounts(Data(json.utf8)), as: UTF8.self)
    #expect(!redacted.contains("example.com"))
    #expect(redacted.components(separatedBy: Combine.accountPlaceholder).count == 4)
    #expect(redacted.contains(#"GoogleDrive-<account>\/My Drive\/x"#))
    _ = try JSONSerialization.jsonObject(with: Data(redacted.utf8))
  }

  @Test("Una misura senza Drive resta identica")
  func otherMeasurementsAreUnchanged() {
    let data = Data(#"{"root" : "/Volumes/SPIKE02APFS/spike02"}"#.utf8)
    #expect(Combine.redactingAccounts(data) == data)
  }
}
