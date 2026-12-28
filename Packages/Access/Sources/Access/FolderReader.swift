import Foundation
import UniformTypeIdentifiers
/// Un elemento diretto di una cartella, descritto dai soli attributi del filesystem.
public struct FolderEntry: Sendable, Equatable {
  public let url: URL
  public let contentType: UTType?
  public let isDirectory: Bool
  public var name: String { url.lastPathComponent }
  public init(url: URL, contentType: UTType?, isDirectory: Bool) {
    self.url = url
    self.contentType = contentType
    self.isDirectory = isDirectory
  }
}
/// Lettura di una cartella: il contratto che `Catalog` usa e che i test sostituiscono.
public protocol FolderReading: Sendable {
  func isFolder(_ url: URL) async -> Bool
  func entries(of folder: URL) async throws -> [FolderEntry]
}
/// Unico punto del prodotto che legge una cartella. Non apre alcun file.
public actor FolderReader: FolderReading {
  public init() {}
  public func isFolder(_ url: URL) -> Bool {
    let values = try? url.resolvingSymlinksInPath()
      .resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
    return values?.isDirectory == true && values?.isPackage != true
  }
  public func entries(of folder: URL) throws -> [FolderEntry] {
    let keys: Set<URLResourceKey> = [.contentTypeKey, .isDirectoryKey]
    let urls = try FileManager.default.contentsOfDirectory(
      at: folder.resolvingSymlinksInPath(), includingPropertiesForKeys: Array(keys))
    return urls.map { url in
      let values = try? url.resourceValues(forKeys: keys)
      return FolderEntry(
        url: url, contentType: values?.contentType, isDirectory: values?.isDirectory ?? false)
    }
  }
}
