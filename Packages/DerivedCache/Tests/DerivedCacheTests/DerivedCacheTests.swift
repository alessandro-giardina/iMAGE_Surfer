import Testing

@testable import DerivedCache

@Test func moduleIsLinked() {
  #expect(DerivedCacheModule.name == "DerivedCache")
}
