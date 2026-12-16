import Testing

@testable import Metadata

@Test func moduleIsLinked() {
  #expect(MetadataModule.name == "Metadata")
}
