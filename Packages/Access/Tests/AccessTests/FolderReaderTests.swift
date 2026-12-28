import CryptoKit
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import Access
private let mixedFolder = URL(filePath: #filePath)
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent()
  .appending(path: "Tests/Fixtures/mixed-folder")
private func withTemporaryFolder(_ body: (URL) async throws -> Void) async throws {
  let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  try await body(folder)
}
@Test func listsOnlyDirectChildrenIncludingHiddenFiles() async throws {
  try await withTemporaryFolder { folder in
    let nested = folder.appending(path: "sotto")
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    try Data().write(to: nested.appending(path: "dentro.jpg"))
    try Data().write(to: folder.appending(path: ".nascosto"))
    let entries = try await FolderReader().entries(of: folder)
    #expect(Set(entries.map(\.name)) == ["sotto", ".nascosto"])
    #expect(entries.first { $0.name == "sotto" }?.isDirectory == true)
  }
}
@Test func typesAFileItCannotOpen() async throws {
  try await withTemporaryFolder { folder in
    let file = folder.appending(path: "chiusa.jpg")
    try Data("testo".utf8).write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
    let entries = try await FolderReader().entries(of: folder)
    #expect(entries.first?.contentType == .jpeg)
  }
}
@Test func tellsFoldersFromFilesPackagesAndMissingItems() async throws {
  try await withTemporaryFolder { folder in
    let file = folder.appending(path: "foto.jpg")
    let package = folder.appending(path: "Prova.app")
    let link = folder.appending(path: "collegamento")
    try Data().write(to: file)
    try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
    let reader = FolderReader()
    #expect(await reader.isFolder(folder))
    #expect(await reader.isFolder(link))
    #expect(await !reader.isFolder(file))
    #expect(await !reader.isFolder(package))
    #expect(await !reader.isFolder(folder.appending(path: "assente")))
  }
}
@Test func readingLeavesEveryFileUntouched() async throws {
  try await withTemporaryFolder { folder in
    let copy = folder.appending(path: "mixed-folder")
    try FileManager.default.copyItem(at: mixedFolder, to: copy)
    let before = try fingerprint(of: copy)
    #expect(before.count == 20)
    _ = try await FolderReader().entries(of: copy)
    #expect(try fingerprint(of: copy) == before)
  }
}
private func fingerprint(of folder: URL) throws -> [String: String] {
  var result: [String: String] = [:]
  for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
    let file = folder.appending(path: name)
    let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
    let digest = SHA256.hash(data: try Data(contentsOf: file))
    let date = attributes[.modificationDate] as? Date
    let mode = attributes[.posixPermissions] as? Int
    result[name] = "\(digest) \(date?.timeIntervalSince1970 ?? 0) \(mode ?? 0)"
  }
  return result
}
