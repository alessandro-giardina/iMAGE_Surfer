import AppKit
import SwiftUI
import Testing
@testable import DesignSystem
private func items(_ names: [String]) -> [ImageGridItem] {
  names.map { ImageGridItem(id: URL(filePath: "/prova/\($0)"), name: $0) }
}
@MainActor
@Test func showsOneCellPerItemWithItsNameAndFollowsUpdates() throws {
  let names = (1...12).map { "foto-\($0).jpg" }
  let host = NSHostingView(rootView: ImageGridView(items: items(names)))
  host.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
  let window = NSWindow(
    contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
  window.contentView = host
  #expect(try shownNames(in: host) == Set(names))
  host.rootView = ImageGridView(items: items(["altra.png"]))
  #expect(try shownNames(in: host) == ["altra.png"])
}
@MainActor
private func shownNames(in host: NSView) throws -> Set<String> {
  host.layoutSubtreeIfNeeded()
  let collection = try #require(collectionView(in: host))
  collection.layoutSubtreeIfNeeded()
  let names = collection.visibleItems().compactMap { $0.textField?.stringValue }
  #expect(names.count == collection.numberOfItems(inSection: 0))
  return Set(names)
}
@MainActor
private func collectionView(in view: NSView) -> NSCollectionView? {
  if let match = view as? NSCollectionView { return match }
  return view.subviews.lazy.compactMap { collectionView(in: $0) }.first
}
