import CoreServices
import Darwin
import Foundation

/// Un evento FSEvents così come il registratore lo riceve.
public struct RecordedEvent: Sendable, Equatable {
  /// Il percorso dell'evento (`kFSEventStreamEventExtendedDataPathKey`); vuoto se assente, per
  /// esempio nell'evento di `HistoryDone`.
  public var path: String
  /// I flag grezzi (`kFSEventStreamEventFlag*`).
  public var flags: UInt32
  public var eventId: UInt64
  /// L'identificatore di file dei dati estesi (`kFSEventStreamEventExtendedFileIDKey`), se c'è.
  public var fileID: UInt64?
  /// L'istante di arrivo nel callback, su `CLOCK_UPTIME_RAW`, in nanosecondi.
  public var uptimeNs: UInt64

  public init(path: String, flags: UInt32, eventId: UInt64, fileID: UInt64?, uptimeNs: UInt64) {
    self.path = path
    self.flags = flags
    self.eventId = eventId
    self.fileID = fileID
    self.uptimeNs = uptimeNs
  }

  /// I flag decodificati per nome.
  public var flagNames: [String] { EventFlags.decode(flags) }

  /// Vero se l'evento segna la fine della riproduzione della cronologia.
  public var isHistoryDone: Bool { flags & EventFlags.historyDone != 0 }

  /// Vero se l'evento riguarda un file marcatore della guardia (`VolumeGuard.markerPrefix`), che
  /// la guardia di `network-smb` scrive e rimuove nella radice osservata.
  public var isGuardMarker: Bool { path.contains(VolumeGuard.markerPrefix) }
}

/// Errori del registratore.
public enum EventRecorderError: Error, Equatable, CustomStringConvertible, LocalizedError {
  /// `FSEventStreamCreate` o `FSEventStreamStart` non sono riusciti.
  case startFailed(String)

  public var description: String {
    switch self {
    case .startFailed(let reason): "flusso FSEvents non avviato: \(reason)"
    }
  }

  public var errorDescription: String? { description }
}

/// Un registratore FSEvents: un `FSEventStream` sui percorsi dati, con i flag
/// `FileEvents | NoDefer | WatchRoot | UseCFTypes | UseExtendedData`, su una `DispatchQueue`
/// dedicata. Ogni evento ricevuto si accoda sotto `NSLock`.
///
/// Il registratore non decide nulla: debounce e riconciliazione appartengono al prodotto. Fra
/// `start()` e `stop()` il contesto del flusso trattiene il registratore; `stop()` va chiamato,
/// di norma in un `defer`.
public final class EventRecorder: @unchecked Sendable {
  /// I flag di creazione del flusso.
  public static let createFlags = FSEventStreamCreateFlags(
    kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer
      | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagUseCFTypes
      | kFSEventStreamCreateFlagUseExtendedData)
  /// `kFSEventStreamEventIdSinceNow`: solo gli eventi successivi all'avvio.
  public static let sinceNow = FSEventStreamEventId(kFSEventStreamEventIdSinceNow)
  /// Il passo dei cicli di attesa.
  static let pollInterval: TimeInterval = 0.01

  public let paths: [String]
  public let sinceWhen: FSEventStreamEventId
  public let latency: CFTimeInterval

  private let lock = NSLock()
  private var recorded: [RecordedEvent] = []
  private var stream: FSEventStreamRef?
  private var retainedSelf: Unmanaged<EventRecorder>?
  private let queue = DispatchQueue(label: "fsbench.event-recorder")

  /// - Parameters:
  ///   - paths: i percorsi osservati.
  ///   - sinceWhen: l'id dal quale riprodurre la cronologia; `sinceNow` per i soli eventi nuovi.
  ///   - latency: la latenza del flusso, 0,05 s.
  public init(
    paths: [String], sinceWhen: FSEventStreamEventId = EventRecorder.sinceNow,
    latency: CFTimeInterval = 0.05
  ) {
    self.paths = paths
    self.sinceWhen = sinceWhen
    self.latency = latency
  }

  /// Crea e avvia il flusso. Il contesto è un puntatore `Unmanaged` che trattiene il registratore
  /// fino a `stop()`.
  ///
  /// - Throws: `EventRecorderError.startFailed` se il flusso non si crea o non parte.
  public func start() throws {
    lock.lock()
    defer { lock.unlock() }
    guard stream == nil else { return }
    let retained = Unmanaged.passRetained(self)
    var context = FSEventStreamContext(
      version: 0, info: retained.toOpaque(), retain: nil, release: nil, copyDescription: nil)
    guard
      let created = FSEventStreamCreate(
        nil,
        { _, info, count, eventPaths, eventFlags, eventIds in
          guard let info else { return }
          let recorder = Unmanaged<EventRecorder>.fromOpaque(info).takeUnretainedValue()
          recorder.receive(
            count: count, paths: eventPaths, flags: eventFlags, ids: eventIds,
            uptimeNs: clock_gettime_nsec_np(CLOCK_UPTIME_RAW))
        }, &context, paths as CFArray, sinceWhen, latency, Self.createFlags)
    else {
      retained.release()
      throw EventRecorderError.startFailed("FSEventStreamCreate su \(paths)")
    }
    FSEventStreamSetDispatchQueue(created, queue)
    guard FSEventStreamStart(created) else {
      FSEventStreamInvalidate(created)
      FSEventStreamRelease(created)
      retained.release()
      throw EventRecorderError.startFailed("FSEventStreamStart su \(paths)")
    }
    stream = created
    retainedSelf = retained
  }

  /// Il callback: legge il `CFArray` di `CFDictionary` dei dati estesi e accoda gli eventi.
  private func receive(
    count: Int, paths eventPaths: UnsafeMutableRawPointer,
    flags: UnsafePointer<FSEventStreamEventFlags>, ids: UnsafePointer<FSEventStreamEventId>,
    uptimeNs: UInt64
  ) {
    let array = Unmanaged<NSArray>.fromOpaque(eventPaths).takeUnretainedValue()
    var batch: [RecordedEvent] = []
    for index in 0..<count {
      let entry = index < array.count ? array[index] as? NSDictionary : nil
      let path = entry?[kFSEventStreamEventExtendedDataPathKey as String] as? String ?? ""
      let fileID = (entry?[kFSEventStreamEventExtendedFileIDKey as String] as? NSNumber)?
        .uint64Value
      batch.append(
        RecordedEvent(
          path: path, flags: flags[index], eventId: ids[index], fileID: fileID,
          uptimeNs: uptimeNs))
    }
    lock.lock()
    recorded.append(contentsOf: batch)
    lock.unlock()
  }

  /// Gli eventi ricevuti finora, nell'ordine di arrivo.
  public func events() -> [RecordedEvent] {
    lock.lock()
    defer { lock.unlock() }
    return recorded
  }

  /// Il primo evento ricevuto che soddisfa `predicate`, controllando ogni 10 ms fino a `timeout`
  /// secondi; `nil` alla scadenza, che è un esito e non un errore.
  public func waitFor(
    timeout: TimeInterval, where predicate: (RecordedEvent) -> Bool
  ) -> RecordedEvent? {
    let deadline = Date().addingTimeInterval(timeout)
    while true {
      if let match = events().first(where: predicate) { return match }
      guard Date() < deadline else { return nil }
      Thread.sleep(forTimeInterval: Self.pollInterval)
    }
  }

  /// `FSEventStreamFlushSync`: consegna subito gli eventi in sospeso.
  public func flush() {
    lock.lock()
    let current = stream
    lock.unlock()
    if let current { FSEventStreamFlushSync(current) }
  }

  /// Ferma, invalida e rilascia il flusso, e rilascia il contesto. Si può chiamare più volte.
  public func stop() {
    lock.lock()
    let current = stream
    let retained = retainedSelf
    stream = nil
    retainedSelf = nil
    lock.unlock()
    guard let current else { return }
    FSEventStreamStop(current)
    FSEventStreamInvalidate(current)
    FSEventStreamRelease(current)
    retained?.release()
  }

  /// L'id più alto fra gli eventi ricevuti; se non ne è arrivato nessuno, quello del flusso
  /// (`FSEventStreamGetLatestEventId`) o `sinceWhen`.
  public var lastEventId: UInt64 {
    lock.lock()
    defer { lock.unlock() }
    if let highest = recorded.map(\.eventId).max(), highest > 0 { return highest }
    if let stream { return FSEventStreamGetLatestEventId(stream) }
    return sinceWhen
  }

  /// L'UUID dell'archivio FSEvents del volume di `path` (`FSEventsCopyUUIDForDevice`), oppure
  /// `nil` se l'archivio è assente o il percorso non esiste.
  public static func storeUUID(forPath path: String) -> String? {
    var status = stat()
    guard stat(path, &status) == 0 else { return nil }
    return VolumeInspector.fsEventsStoreUUID(device: status.st_dev)
  }
}
