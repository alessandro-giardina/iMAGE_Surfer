import CoreServices
import Foundation

/// La decodifica dei flag di un evento FSEvents (`kFSEventStreamEventFlag*` di
/// `CoreServices/FSEvents.h`) nei loro nomi, senza il prefisso.
public enum EventFlags {
  /// I flag noti, nell'ordine dei bit: è l'ordine dei nomi restituiti da `decode(_:)`.
  public static let known: [(bit: UInt32, name: String)] = [
    (UInt32(kFSEventStreamEventFlagMustScanSubDirs), "MustScanSubDirs"),
    (UInt32(kFSEventStreamEventFlagUserDropped), "UserDropped"),
    (UInt32(kFSEventStreamEventFlagKernelDropped), "KernelDropped"),
    (UInt32(kFSEventStreamEventFlagEventIdsWrapped), "EventIdsWrapped"),
    (UInt32(kFSEventStreamEventFlagHistoryDone), "HistoryDone"),
    (UInt32(kFSEventStreamEventFlagRootChanged), "RootChanged"),
    (UInt32(kFSEventStreamEventFlagMount), "Mount"),
    (UInt32(kFSEventStreamEventFlagUnmount), "Unmount"),
    (UInt32(kFSEventStreamEventFlagItemCreated), "ItemCreated"),
    (UInt32(kFSEventStreamEventFlagItemRemoved), "ItemRemoved"),
    (UInt32(kFSEventStreamEventFlagItemInodeMetaMod), "ItemInodeMetaMod"),
    (UInt32(kFSEventStreamEventFlagItemRenamed), "ItemRenamed"),
    (UInt32(kFSEventStreamEventFlagItemModified), "ItemModified"),
    (UInt32(kFSEventStreamEventFlagItemFinderInfoMod), "ItemFinderInfoMod"),
    (UInt32(kFSEventStreamEventFlagItemChangeOwner), "ItemChangeOwner"),
    (UInt32(kFSEventStreamEventFlagItemXattrMod), "ItemXattrMod"),
    (UInt32(kFSEventStreamEventFlagItemIsFile), "ItemIsFile"),
    (UInt32(kFSEventStreamEventFlagItemIsDir), "ItemIsDir"),
    (UInt32(kFSEventStreamEventFlagItemIsSymlink), "ItemIsSymlink"),
    (UInt32(kFSEventStreamEventFlagOwnEvent), "OwnEvent"),
    (UInt32(kFSEventStreamEventFlagItemIsHardlink), "ItemIsHardlink"),
    (UInt32(kFSEventStreamEventFlagItemIsLastHardlink), "ItemIsLastHardlink"),
    (UInt32(kFSEventStreamEventFlagItemCloned), "ItemCloned"),
  ]

  /// `kFSEventStreamEventFlagHistoryDone`: la fine della riproduzione della cronologia.
  public static let historyDone = UInt32(kFSEventStreamEventFlagHistoryDone)

  /// I nomi dei bit impostati in `flags`, dal bit meno significativo. Un bit che `FSEvents.h` non
  /// dichiara diventa `bit<n>`, con `n` da 0.
  public static func decode(_ flags: UInt32) -> [String] {
    (0..<32).compactMap { index -> String? in
      let bit = UInt32(1) << UInt32(index)
      guard flags & bit != 0 else { return nil }
      return known.first { $0.bit == bit }?.name ?? "bit\(index)"
    }
  }

  /// L'unione dei nomi di `lists`, senza ripetizioni, nell'ordine dei bit; i bit sconosciuti in
  /// coda, in ordine di comparsa.
  public static func union(_ lists: [[String]]) -> [String] {
    let present = Set(lists.joined())
    let ordered = known.map(\.name).filter(present.contains)
    var unknown: [String] = []
    for name in lists.joined() where !ordered.contains(name) && !unknown.contains(name) {
      unknown.append(name)
    }
    return ordered + unknown
  }

  /// I nomi uniti con `|`, come nelle righe `PROVA`; `-` se non ce n'è nessuno.
  public static func terminalValue(_ names: [String]) -> String {
    names.isEmpty ? "-" : names.joined(separator: "|")
  }
}
