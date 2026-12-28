import Access
import Foundation
import Observation
/// La cartella aperta: una sola alla volta, vale l'ultima richiesta accettata.
@MainActor
@Observable
public final class FolderSession {
  public enum Notice: Equatable, Sendable {
    case notAFolder
    case unreadable(name: String)
    public var message: String {
      switch self {
      case .notAFolder: "Trascina una cartella, non un file"
      case .unreadable(let name): "Impossibile leggere la cartella «\(name)»"
      }
    }
  }
  public private(set) var contents: FolderContents?
  public private(set) var notice: Notice?
  public var title: String { contents?.folder.lastPathComponent ?? "iMAGE Surfer" }
  @ObservationIgnored private let reader: any FolderReading
  @ObservationIgnored private var lastTicket = 0
  @ObservationIgnored private var acceptedTicket = 0
  public init(reader: any FolderReading) {
    self.reader = reader
  }
  /// Apre la prima cartella fra gli elementi ricevuti; se non ce n'è, lascia tutto com'è e avvisa.
  public func open(_ urls: [URL]) async {
    let ticket = takeTicket()
    guard let folder = await firstFolder(in: urls) else {
      notice = .notAFolder
      return
    }
    guard ticket > acceptedTicket else { return }
    acceptedTicket = ticket
    notice = nil
    do {
      let entries = try await reader.entries(of: folder)
      guard ticket == acceptedTicket else { return }
      contents = FolderContents(folder: folder, entries: entries)
    } catch {
      guard ticket == acceptedTicket else { return }
      notice = .unreadable(name: folder.lastPathComponent)
    }
  }
  public func close() {
    acceptedTicket = takeTicket()
    contents = nil
  }
  public func dismissNotice() {
    notice = nil
  }
  private func takeTicket() -> Int {
    lastTicket += 1
    return lastTicket
  }
  private func firstFolder(in urls: [URL]) async -> URL? {
    for url in urls {
      guard await reader.isFolder(url) else { continue }
      return url
    }
    return nil
  }
}
