import Foundation
import Testing

@testable import ProbeKit

@Suite("Sonda dei file non materializzati")
struct DatalessProbeTests {
  @Test("Un file locale non è dataless e ha blocchi allocati")
  func localFileIsNotDataless() throws {
    let directory = try fixtureCopy()
    defer { try? FileManager.default.removeItem(at: directory) }
    let image = directory.appending(path: Fixtures.imageFileName, directoryHint: .notDirectory)

    #expect(DatalessProbe.isDataless(image) == false)
    #expect((DatalessProbe.blocks(image) ?? 0) > 0)
    let signals = DatalessProbe.signals(for: image, volumeClass: .apfsLocal)
    #expect(signals.map(\.signal).contains("SF_DATALESS"))
    #expect(signals.first { $0.signal == "SF_DATALESS" }?.value == "no")
    #expect(signals.first { $0.signal == "st_blocks==0" }?.value == "no")
    #expect(DatalessProbe.isDataless(directory.appending(path: "assente.jpg")) == nil)
  }

  @Test("La decodifica di 0x40000000 in st_flags dà dataless")
  func decodesDatalessFlag() {
    #expect(DatalessProbe.isDataless(flags: 0x4000_0000))
    #expect(DatalessProbe.isDataless(flags: 0x4000_0040))
    #expect(!DatalessProbe.isDataless(flags: 0))
    #expect(!DatalessProbe.isDataless(flags: 0x40))
  }

  @Test("withMaterializationOff restituisce senza errore e ripristina la politica del thread")
  func materializationOffRestores() throws {
    let inside = try DatalessProbe.withMaterializationOff { DatalessProbe.currentThreadPolicy() }
    #expect(inside == DatalessProbe.materializeOff)
    #expect(DatalessProbe.currentThreadPolicy() == DatalessProbe.materializeDefault)

    struct Boom: Error {}
    #expect(throws: Boom.self) {
      try DatalessProbe.withMaterializationOff { throw Boom() }
    }
    #expect(DatalessProbe.currentThreadPolicy() == DatalessProbe.materializeDefault)
  }

  @Test("I 24 file della preparazione: 3 per operazione da O1 a O6 e 1 per materialize-off")
  func preparationLayout() {
    let slots = DatalessTrials.slots
    #expect(slots.count == 24)
    #expect(Set(slots.map(\.index)) == Set(1...24))
    for op in DatalessOp.fileOperations {
      #expect(slots.filter { $0.op == op && $0.policy == .default }.count == 3)
      #expect(slots.filter { $0.op == op && $0.policy == .materializeOff }.count == 1)
    }
    #expect(slots.first?.relativePath == "O1-enumerate/D01.jpg")
    #expect(slots.last?.relativePath == "materialize-off/O6-read-content/D24.jpg")
  }

  @Test("Le operazioni O1-O6 su un file locale riescono senza errore")
  func operationsOnLocalFile() throws {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "spike02-dataless-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appending(path: "D01.jpg", directoryHint: .notDirectory)
    let size = try makeNoiseJPEG(at: file, width: 120, height: 90, quality: 0.9, seed: 1)
    #expect(size > 0)
    for op in DatalessOp.allCases {
      try DatalessTrials.perform(op, on: file)
    }
  }
}
