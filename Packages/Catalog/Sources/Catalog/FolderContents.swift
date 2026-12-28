import Access
import Foundation
import UniformTypeIdentifiers
public struct FolderImage: Sendable, Equatable, Identifiable {
  public let url: URL
  public var id: URL { url }
  public var name: String { url.lastPathComponent }
}
public struct FolderContents: Sendable, Equatable {
  public let folder: URL
  public let images: [FolderImage]
  public let linkedCount: Int
  public let otherCount: Int
  public init(folder: URL, entries: [FolderEntry]) {
    let images = entries.filter { !$0.isDirectory && $0.contentType?.conforms(to: .image) == true }
    let sidecarNames = Set(images.map { $0.name + ".xmp" })
    let linked = entries.filter { !$0.isDirectory && sidecarNames.contains($0.name) }
    self.folder = folder
    self.images = images.map { FolderImage(url: $0.url) }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    linkedCount = linked.count
    otherCount = entries.count - images.count - linked.count
  }
  /// Indicazione sotto la griglia. Le immagini compaiono sempre, le altre voci solo se presenti.
  public var summary: String {
    var parts = [images.count == 1 ? "1 immagine" : "\(images.count) immagini"]
    if linkedCount > 0 {
      parts.append(linkedCount == 1 ? "1 file collegato" : "\(linkedCount) file collegati")
    }
    if otherCount > 0 {
      parts.append(otherCount == 1 ? "1 altro elemento" : "\(otherCount) altri elementi")
    }
    return parts.joined(separator: " · ")
  }
}
