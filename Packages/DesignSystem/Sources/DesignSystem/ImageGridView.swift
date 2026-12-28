import AppKit
import SwiftUI
/// Una cella della griglia: identificatore stabile e nome mostrato.
public struct ImageGridItem: Sendable, Equatable, Identifiable {
  public let id: URL
  public let name: String
  public init(id: URL, name: String) {
    self.id = id
    self.name = name
  }
}
/// Griglia di immagini: ponte SwiftUI su `NSCollectionView`, che riusa le celle.
public struct ImageGridView: NSViewRepresentable {
  public let items: [ImageGridItem]
  public init(items: [ImageGridItem]) { self.items = items }
  public func makeCoordinator() -> Coordinator { Coordinator(items: items) }
  public func makeNSView(context: Context) -> NSScrollView {
    let layout = NSCollectionViewFlowLayout()
    layout.itemSize = NSSize(width: 160, height: 160)
    layout.minimumInteritemSpacing = 12
    layout.minimumLineSpacing = 12
    layout.sectionInset = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
    let collection = NSCollectionView()
    collection.collectionViewLayout = layout
    collection.register(ImageGridCell.self, forItemWithIdentifier: ImageGridCell.identifier)
    collection.dataSource = context.coordinator
    collection.setAccessibilityLabel("Immagini")
    let scroll = NSScrollView()
    scroll.documentView = collection
    scroll.hasVerticalScroller = true
    return scroll
  }
  public func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard context.coordinator.items != items else { return }
    context.coordinator.items = items
    (scroll.documentView as? NSCollectionView)?.reloadData()
  }
  @MainActor
  public final class Coordinator: NSObject, NSCollectionViewDataSource {
    var items: [ImageGridItem]
    init(items: [ImageGridItem]) { self.items = items }
    public func collectionView(
      _ collectionView: NSCollectionView, numberOfItemsInSection section: Int
    ) -> Int { items.count }
    public func collectionView(
      _ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath
    ) -> NSCollectionViewItem {
      let item = collectionView.makeItem(
        withIdentifier: ImageGridCell.identifier, for: indexPath)
      (item as? ImageGridCell)?.show(items[indexPath.item])
      return item
    }
  }
}
final class ImageGridCell: NSCollectionViewItem {
  static let identifier = NSUserInterfaceItemIdentifier("ImageGridCell")
  private let nameField = NSTextField(labelWithString: "")
  override func loadView() {
    let symbol = NSImageView(
      image: NSImage(systemSymbolName: "photo", accessibilityDescription: nil) ?? NSImage())
    symbol.symbolConfiguration = .init(pointSize: 32, weight: .light)
    symbol.contentTintColor = .secondaryLabelColor
    symbol.translatesAutoresizingMaskIntoConstraints = false
    let frame = NSBox()
    frame.boxType = .custom
    frame.cornerRadius = 6
    frame.borderColor = .separatorColor
    frame.fillColor = .quaternarySystemFill
    frame.addSubview(symbol)
    nameField.alignment = .center
    nameField.lineBreakMode = .byTruncatingMiddle
    nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let stack = NSStackView(views: [frame, nameField])
    stack.orientation = .vertical
    stack.spacing = 6
    NSLayoutConstraint.activate([
      symbol.centerXAnchor.constraint(equalTo: frame.centerXAnchor),
      symbol.centerYAnchor.constraint(equalTo: frame.centerYAnchor),
      frame.widthAnchor.constraint(equalTo: stack.widthAnchor),
      nameField.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
    ])
    view = stack
    textField = nameField
  }
  func show(_ item: ImageGridItem) {
    nameField.stringValue = item.name
    nameField.toolTip = item.name
  }
}
