import Testing

@testable import Access

@Test func moduleIsLinked() {
  #expect(AccessModule.name == "Access")
}
