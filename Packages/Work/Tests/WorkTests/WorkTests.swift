import Testing

@testable import Work

@Test func moduleIsLinked() {
  #expect(WorkModule.name == "Work")
}
