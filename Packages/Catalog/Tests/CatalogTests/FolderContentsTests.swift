import Access
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import Catalog
private let folder = URL(filePath: "/prova")
private func contents(_ names: [String], folders: [String] = []) -> FolderContents {
  let files = names.map { name in
    let type = UTType(filenameExtension: (name as NSString).pathExtension)
    return FolderEntry(url: folder.appending(path: name), contentType: type, isDirectory: false)
  }
  let nested = folders.map {
    FolderEntry(url: folder.appending(path: $0), contentType: .folder, isDirectory: true)
  }
  return FolderContents(folder: folder, entries: files + nested)
}
@MainActor
@Test func mixedFolderFixtureShowsTwelveImagesAndTheCounts() async {
  let fixture = URL(filePath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "Tests/Fixtures/mixed-folder")
  let session = FolderSession(reader: FolderReader())
  await session.open([fixture])
  #expect(session.title == "mixed-folder")
  #expect(
    session.contents?.images.map(\.name) == [
      "autunno.tiff", "colline.heic", "DSC_0101.JPG", "DSC_0102.JPG", "fiume.png", "lago.heif",
      "mercato.jpeg", "non-immagine.jpg", "ponte.jpg", "portico.jpg", "schermata.png",
      "tramonto.HEIC",
    ])
  #expect(session.contents?.summary == "12 immagini · 3 file collegati · 5 altri elementi")
}
@Test func onlyASidecarNamedAfterAPresentImageIsLinked() {
  let result = contents(["foto.jpg", "foto.jpg.xmp", "foto.xmp", "assente.jpg.xmp"])
  #expect(result.linkedCount == 1)
  #expect(result.otherCount == 2)
}
@Test func subfoldersAreOtherItemsEvenWithAnImageName() {
  let result = contents(["foto.jpg"], folders: ["sotto", "album.jpg"])
  #expect(result.images.map(\.name) == ["foto.jpg"])
  #expect(result.otherCount == 2)
}
@Test func namesFollowTheFinderOrder() {
  #expect(
    contents(["img10.jpg", "img2.jpg", "IMG1.jpg"]).images.map(\.name) == [
      "IMG1.jpg", "img2.jpg", "img10.jpg",
    ])
}
@Test(arguments: [
  ([String](), "0 immagini"),
  (["a.pdf", "b.zip"], "0 immagini · 2 altri elementi"),
  (["a.jpg", "a.jpg.xmp", "b.pdf"], "1 immagine · 1 file collegato · 1 altro elemento"),
])
func summaryOmitsEmptyPartsAndUsesTheSingular(names: [String], expected: String) {
  #expect(contents(names).summary == expected)
}
