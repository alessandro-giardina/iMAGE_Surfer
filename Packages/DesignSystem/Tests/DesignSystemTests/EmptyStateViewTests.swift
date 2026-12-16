import Testing

@testable import DesignSystem

@MainActor
@Test func carriesTitleAndSymbol() {
  let view = EmptyStateView(title: "Nessuna cartella aperta", systemImage: "folder")
  #expect(view.title == "Nessuna cartella aperta")
  #expect(view.systemImage == "folder")
}
