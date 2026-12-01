import CoreServices
import Testing

@testable import ProbeKit

@Suite("Decodifica dei flag FSEvents")
struct EventFlagsTests {
  @Test("ItemCreated|ItemIsFile dà esattamente i due nomi, nell'ordine dei bit")
  func createdFile() {
    let flags = UInt32(kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemIsFile)
    #expect(EventFlags.decode(flags) == ["ItemCreated", "ItemIsFile"])
  }

  @Test("un bit che FSEvents.h non dichiara diventa bit<n>")
  func unknownBit() {
    #expect(EventFlags.decode(UInt32(1) << 24) == ["bit24"])
    #expect(
      EventFlags.decode(UInt32(kFSEventStreamEventFlagMount) | UInt32(1) << 31)
        == ["Mount", "bit31"])
  }

  @Test("nessun bit, nessun nome; ogni flag dichiarato ha il suo nome")
  func emptyAndKnown() {
    #expect(EventFlags.decode(0).isEmpty)
    for (bit, name) in EventFlags.known {
      #expect(EventFlags.decode(bit) == [name])
    }
    #expect(EventFlags.known.count == 23)
  }

  @Test(
    "l'unione dei nomi segue l'ordine dei bit, senza ripetizioni, con i bit sconosciuti in coda")
  func union() {
    #expect(
      EventFlags.union([["ItemIsFile", "ItemCreated"], ["bit24", "Unmount", "ItemCreated"]])
        == ["Unmount", "ItemCreated", "ItemIsFile", "bit24"])
    #expect(EventFlags.terminalValue([]) == "-")
    #expect(EventFlags.terminalValue(["Mount", "Unmount"]) == "Mount|Unmount")
  }
}

@Suite("Esclusione degli eventi sui marcatori della guardia")
struct GuardMarkerExclusionTests {
  static let root = "/Volumes/spike02-smb/spike02"
  static let marker = "\(root)/\(VolumeGuard.markerPrefix)0B7E1F2A-0000-4000-8000-000000000001"

  static func event(_ path: String, _ flags: Int, id: UInt64, at uptimeNs: UInt64)
    -> RecordedEvent
  {
    RecordedEvent(
      path: path, flags: UInt32(flags), eventId: id, fileID: nil, uptimeNs: uptimeNs)
  }

  /// L'impronta del marcatore della guardia: creato, scritto, con un xattr, poi rimosso.
  static func markerFootprint(from id: UInt64, at uptimeNs: UInt64) -> [RecordedEvent] {
    [
      event(
        marker,
        kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemModified
          | kFSEventStreamEventFlagItemXattrMod | kFSEventStreamEventFlagItemIsFile,
        id: id, at: uptimeNs),
      event(
        marker, kFSEventStreamEventFlagItemRemoved | kFSEventStreamEventFlagItemIsFile,
        id: id + 1, at: uptimeNs + 1),
    ]
  }

  @Test("il percorso con il prefisso del marcatore è un evento della guardia, gli altri no")
  func markerRecognition() {
    let footprint = Self.markerFootprint(from: 1, at: 1)
    #expect(footprint.allSatisfy { $0.isGuardMarker })
    #expect(
      !Self.event(Self.root, kFSEventStreamEventFlagMustScanSubDirs, id: 3, at: 3).isGuardMarker)
    #expect(!Self.event("\(Self.root)/events/e04-1.txt", 0, id: 4, at: 4).isGuardMarker)
  }

  @Test(
    "E04: i flag del marcatore sono esclusi da ogni fase, MustScanSubDirs, Unmount e Mount restano")
  func phaseFlagsExcludeMarker() {
    let remountStart: UInt64 = 1_000
    let end: UInt64 = 2_000
    // La guardia prima dello smontaggio, poi lo smontaggio; la guardia dopo il rimontaggio.
    let root =
      Self.markerFootprint(from: 1, at: 100)
      + [Self.event(Self.root, kFSEventStreamEventFlagMustScanSubDirs, id: 3, at: 200)]
      + Self.markerFootprint(from: 4, at: 1_500)
    let parent =
      Self.markerFootprint(from: 1, at: 100)
      + [
        Self.event("/Volumes/spike02-smb", kFSEventStreamEventFlagUnmount, id: 3, at: 200),
        Self.event("/Volumes/spike02-smb", kFSEventStreamEventFlagMount, id: 4, at: 1_200),
      ]
      + Self.markerFootprint(from: 5, at: 1_500)

    let phases = EventBench.phaseFlags(
      root: root, parent: parent, remountStart: remountStart, end: end)

    #expect(phases[EventRep.Phase.rootUnmount.rawValue] == ["MustScanSubDirs"])
    #expect(phases[EventRep.Phase.rootRemount.rawValue] == [])
    #expect(phases[EventRep.Phase.parentUnmount.rawValue] == ["Unmount"])
    #expect(phases[EventRep.Phase.parentRemount.rawValue] == ["Mount"])
  }

  @Test("i flag di una lista di eventi escludono il marcatore e tengono gli altri file")
  func flagsExcludeMarker() {
    let events =
      Self.markerFootprint(from: 1, at: 1)
      + [
        Self.event(
          "\(Self.root)/events/e05-1-1.txt",
          kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemIsFile, id: 3, at: 3)
      ]
    #expect(EventTrials.flags(of: events) == ["ItemCreated", "ItemIsFile"])
    #expect(EventTrials.flags(of: Self.markerFootprint(from: 1, at: 1)).isEmpty)
  }
}
