import Testing

@testable import Catalog

@Test func moduleIsLinked() {
  #expect(CatalogModule.name == "Catalog")
}
