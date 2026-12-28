import Access
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import Catalog
/// Lettore finto: le cartelle in `gated` restano in lettura finché il test non le rilascia.
private actor StubReader: FolderReading {
  private let folders: [URL: [String]]
  private let gated: Set<URL>
  private var waiting: [URL: CheckedContinuation<Void, Never>] = [:]
  init(folders: [URL: [String]], gated: Set<URL> = []) {
    self.folders = folders
    self.gated = gated
  }
  func isFolder(_ url: URL) -> Bool { url.pathExtension.isEmpty }
  func entries(of folder: URL) async throws -> [FolderEntry] {
    if gated.contains(folder) { await withCheckedContinuation { waiting[folder] = $0 } }
    guard let names = folders[folder] else { throw CocoaError(.fileReadNoPermission) }
    return names.map {
      FolderEntry(url: folder.appending(path: $0), contentType: .jpeg, isDirectory: false)
    }
  }
  func release(_ folder: URL) async {
    while waiting[folder] == nil { await Task.yield() }
    waiting.removeValue(forKey: folder)?.resume()
  }
}
private let slow = URL(filePath: "/prova/lenta")
private let fast = URL(filePath: "/prova/veloce")
private let file = URL(filePath: "/prova/foto.jpg")
@MainActor
@Test func aFileLeavesTheOpenFolderAndWarns() async {
  let session = FolderSession(reader: StubReader(folders: [fast: ["a.jpg"]]))
  await session.open([fast])
  let before = session.contents
  await session.open([file])
  #expect(session.contents == before)
  #expect(session.title == "veloce")
  #expect(session.notice?.message == "Trascina una cartella, non un file")
}
@MainActor
@Test func theLastRequestedFolderWins() async {
  let reader = StubReader(folders: [slow: ["a.jpg"], fast: ["b.jpg"]], gated: [slow])
  let session = FolderSession(reader: reader)
  let first = Task { await session.open([slow]) }
  while await !reader.isWaiting(slow) { await Task.yield() }
  await session.open([fast])
  await reader.release(slow)
  await first.value
  #expect(session.title == "veloce")
}
@MainActor
@Test func aFileDroppedDuringAnOpenDoesNotCancelIt() async {
  let reader = StubReader(folders: [slow: ["a.jpg"]], gated: [slow])
  let session = FolderSession(reader: reader)
  let first = Task { await session.open([slow]) }
  while await !reader.isWaiting(slow) { await Task.yield() }
  await session.open([file])
  await reader.release(slow)
  await first.value
  #expect(session.title == "lenta")
  #expect(session.notice == .notAFolder)
}
@MainActor
@Test func anUnreadableFolderKeepsThePreviousOne() async {
  let session = FolderSession(reader: StubReader(folders: [fast: ["a.jpg"]]))
  await session.open([fast])
  await session.open([slow])
  #expect(session.title == "veloce")
  #expect(session.notice?.message == "Impossibile leggere la cartella «lenta»")
}
extension StubReader {
  fileprivate func isWaiting(_ folder: URL) -> Bool { waiting[folder] != nil }
}
