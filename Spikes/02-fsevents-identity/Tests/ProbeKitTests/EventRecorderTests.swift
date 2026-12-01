import CoreServices
import Darwin
import Foundation
import Testing

@testable import ProbeKit

/// Il registratore FSEvents e le prove sugli eventi, sul volume interno e su immagini APFS di
/// prova. Non si asseriscono flag specifici di smontaggio: sono la misura, non l'oracolo dello
/// strumento.
@Suite("Registratore FSEvents e prove sugli eventi", .serialized)
struct EventRecorderTests {
  /// Il binario `fsbench` costruito insieme alla suite: il processo figlio di `external-op`.
  static var fsbench: String {
    ProbePaths.packageRoot.appending(path: ".build/debug/fsbench", directoryHint: .notDirectory)
      .fileSystemPath
  }

  /// Una directory nuova sul volume interno, sotto `.data/tests/`.
  static func internalDirectory() throws -> URL {
    let directory = ProbePaths.packageRoot.appending(
      path: ".data/tests/events-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  /// La configurazione `external-apfs` dell'immagine, con la radice creata.
  static func externalConfig(_ image: TestImage) throws -> (VolumeConfig, URL) {
    let root = try image.makeRoot()
    let device = VolumeInspector.inspect(
      ClassConfig(volumeClass: .externalAPFS, root: root.fileSystemPath)
    ).deviceIdentifier
    let config = VolumeConfig(classes: [
      ClassConfig(
        volumeClass: .externalAPFS, root: root.fileSystemPath, deviceIdentifier: device)
    ])
    return (config, root)
  }

  static func hasFlag(_ event: RecordedEvent, _ flag: Int) -> Bool {
    event.flags & UInt32(flag) != 0
  }

  @Test(
    "una creazione sul volume interno produce ItemCreated entro 5 s, con fileID uguale a st_ino")
  func creationCarriesInode() throws {
    let directory = try Self.internalDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let recorder = EventRecorder(paths: [directory.fileSystemPath])
    try recorder.start()
    defer { recorder.stop() }
    Thread.sleep(forTimeInterval: 0.1)

    let file = directory.appending(path: "creato.txt", directoryHint: .notDirectory)
    try Data("creato\n".utf8).write(to: file, options: .withoutOverwriting)
    let target = VolumeGuard.canonicalPath(file.fileSystemPath)
    let event = recorder.waitFor(timeout: 5) {
      $0.path == target && Self.hasFlag($0, kFSEventStreamEventFlagItemCreated)
    }

    var status = stat()
    #expect(stat(file.fileSystemPath, &status) == 0)
    let created = try #require(event, "nessun ItemCreated entro 5 s")
    #expect(created.flagNames.contains("ItemCreated"))
    #expect(created.fileID == UInt64(status.st_ino))
    #expect(created.eventId > 0)
    #expect(recorder.lastEventId >= created.eventId)
    #expect(EventRecorder.storeUUID(forPath: directory.fileSystemPath) != nil)
  }

  @Test("una rinomina eseguita da external-op produce ItemRenamed")
  func externalRenameIsDelivered() throws {
    let directory = try Self.internalDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = directory.appending(path: "prima.txt", directoryHint: .notDirectory)
    let destination = directory.appending(path: "dopo.txt", directoryHint: .notDirectory)
    try Data("rinomina\n".utf8).write(to: source)
    let recorder = EventRecorder(paths: [directory.fileSystemPath])
    try recorder.start()
    defer { recorder.stop() }
    Thread.sleep(forTimeInterval: 0.2)

    try ExternalOp.rename.invoke(
      [source.fileSystemPath, destination.fileSystemPath], executable: Self.fsbench)
    let targets = Set([source, destination].map { VolumeGuard.canonicalPath($0.fileSystemPath) })
    let event = recorder.waitFor(timeout: 5) {
      targets.contains($0.path) && Self.hasFlag($0, kFSEventStreamEventFlagItemRenamed)
    }
    #expect(event != nil, "nessun ItemRenamed entro 5 s")
    #expect(FileManager.default.fileExists(atPath: destination.fileSystemPath))
  }

  @Test("E01 ed E05 su apfs-local: consegna, latenza, UUID dell'archivio e riproduzione")
  func localTrials() throws {
    try withTemporaryDataDirectory { _ in
      let root = ProbePaths.dataDirectory.appending(
        path: "local/\(VolumeClass.apfsLocal.rootName)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      let config = VolumeConfig(classes: [
        ClassConfig(volumeClass: .apfsLocal, root: root.fileSystemPath)
      ])
      var lines: [String] = []
      let trials = try EventTrials.run(
        volumeClass: .apfsLocal, config: config, repetitions: 1,
        kinds: [.localWrite, .persistedId], allowVirtual: true, executable: Self.fsbench,
        print: { lines.append($0) })

      #expect(trials.map(\.trialId) == ["E01-local-write", "E05-persisted-id"])
      let local = try #require(trials.first?.reps.first)
      #expect(local.delivered == true)
      #expect(local.latencyMs != nil)
      #expect(local.flags.contains("ItemCreated"))
      #expect(lines.first?.hasPrefix("PROVA apfs-local E01-local-write #1 consegnato=sì") == true)

      let persisted = try #require(trials.last?.reps.first)
      #expect(persisted.storeUUIDBefore != nil)
      #expect(persisted.expected == 3)
      #expect(persisted.replayed != nil)
      #expect(lines.last?.contains("replayed=") == true)
      #expect(lines.last?.contains("expected=3") == true)

      let leftovers = try FileManager.default.contentsOfDirectory(
        atPath: root.appending(path: "events").fileSystemPath)
      #expect(leftovers.isEmpty, "file rimasti: \(leftovers)")
    }
  }

  @Test("E03 ed E04 su apfs-local sono non applicabili, con il motivo")
  func localNotApplicable() throws {
    try withTemporaryDataDirectory { _ in
      let root = ProbePaths.dataDirectory.appending(
        path: "local/\(VolumeClass.apfsLocal.rootName)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      let config = VolumeConfig(classes: [
        ClassConfig(volumeClass: .apfsLocal, root: root.fileSystemPath)
      ])
      var lines: [String] = []
      let trials = try EventTrials.run(
        volumeClass: .apfsLocal, config: config, repetitions: 1,
        kinds: [.otherClient, .unmountRemount], allowVirtual: true, print: { lines.append($0) })

      #expect(
        trials.map(\.notApplicableReason) == [
          EventTrials.singleMacReason, MountControl.localNotApplicableReason,
        ])
      #expect(trials.allSatisfy { $0.reps.isEmpty && !$0.manual })
      #expect(lines.allSatisfy { $0.contains("esito=non-applicabile motivo=") })
    }
  }

  @Test("su un'immagine APFS, con l'eccezione, il ciclo di E04 si completa e il volume è rimontato")
  func unmountRemountOnImage() throws {
    let image = try TestImage.make(format: .apfs, volumeName: "SPIKE02APFS", suite: "events")
    defer { image.eject() }
    let (config, root) = try Self.externalConfig(image)
    var lines: [String] = []
    let trials = try EventTrials.run(
      volumeClass: .externalAPFS, config: config, repetitions: 1, kinds: [.unmountRemount],
      allowVirtual: true, observationWindow: 1, print: { lines.append($0) })

    let trial = try #require(trials.first)
    #expect(trial.trialId == "E04-unmount-remount")
    #expect(trial.notApplicableReason == nil)
    let rep = try #require(trial.reps.first)
    #expect(rep.streamSurvivesRemount != nil)
    #expect(
      Set(rep.phaseFlags?.keys.map { $0 } ?? []) == Set(EventRep.Phase.allCases.map(\.rawValue)))
    #expect(lines.count == 1)
    #expect(lines.first?.hasPrefix("PROVA external-apfs E04-unmount-remount #1 ") == true)
    #expect(MountControl.isMountPoint(image.mountPoint.fileSystemPath), "il volume è rimontato")
    #expect(VolumeInspector.isReadableDirectory(root.fileSystemPath))
  }

  @Test("su un'immagine APFS, E05 con il ciclo registra l'UUID dell'archivio prima e dopo")
  func persistedIdOnImage() throws {
    let image = try TestImage.make(format: .apfs, volumeName: "SPIKE02APFS", suite: "events")
    defer { image.eject() }
    let (config, _) = try Self.externalConfig(image)
    var lines: [String] = []
    let trials = try EventTrials.run(
      volumeClass: .externalAPFS, config: config, repetitions: 1, kinds: [.persistedId],
      allowVirtual: true, print: { lines.append($0) })

    let rep = try #require(trials.first?.reps.first)
    #expect(rep.storeUUIDBefore != nil)
    #expect(rep.expected == 3)
    #expect(rep.note?.hasPrefix("ciclo=sì") == true)
    #expect(lines.first?.contains("ciclo=sì replayed=") == true)
    #expect(MountControl.isMountPoint(image.mountPoint.fileSystemPath))
  }

  @Test("unplug-cycle su un'immagine APFS, con estrazione e ricollegamento simulati")
  func simulatedUnplug() throws {
    let image = try TestImage.make(format: .apfs, volumeName: "SPIKE02APFS", suite: "events")
    defer { image.eject() }
    let (config, _) = try Self.externalConfig(image)
    let device = try #require(config[.externalAPFS]?.deviceIdentifier)
    let mountPoint = image.mountPoint.fileSystemPath
    var lines: [String] = []
    var failures: [String] = []
    let result = try ManualTrials.unplugCycle(
      volumeClass: .externalAPFS, config: config, repetitions: 1, allowVirtual: true,
      observationWindow: 1,
      print: { line in
        lines.append(line)
        do {
          if line.hasPrefix("AZIONE: estrai") {
            _ = try MountControl.unmountWithRetry(mountPoint)
          } else if line.hasPrefix("AZIONE: ricollega") {
            try MountControl.mountExternal(device: device, at: mountPoint)
          }
        } catch {
          failures.append("\(error)")
        }
      })

    #expect(failures.isEmpty)
    #expect(result.events.trialId == "E04-unmount-remount")
    #expect(result.events.manual)
    #expect(result.events.reps.first?.streamSurvivesRemount != nil)
    #expect(result.identity.count == Primitive.allCases.count)
    #expect(result.identity.allSatisfy { $0.scenario == .unplug && $0.verdicts.count == 1 })
    #expect(lines.contains("AZIONE: estrai il disco USB SENZA espellerlo"))
    #expect(lines.contains("AZIONE: ricollega il disco"))
    #expect(lines.contains { $0.hasPrefix("PROVA external-apfs A5-unplug #1 ") })
    #expect(MountControl.isMountPoint(mountPoint))
  }

  @Test("erase-history senza l'opzione esplicita lancia prima di toccare qualunque cosa")
  func eraseRequiresOption() {
    #expect(throws: TrialError.guardRefused(.externalAPFS, "serve --consenti-cancellazione")) {
      try ManualTrials.eraseHistory(
        volumeClass: .externalAPFS, config: VolumeConfig(), allowErase: false,
        allowVirtual: true, print: { _ in })
    }
  }

  @Test("erase-history su un'immagine APFS, con l'eccezione: cancella, ricrea la radice, riproduce")
  func eraseOnImage() throws {
    let image = try TestImage.make(format: .apfs, volumeName: "SPIKE02APFS", suite: "events")
    defer { image.eject() }
    let (config, root) = try Self.externalConfig(image)
    let sentinel = root.appending(path: "sentinella.txt", directoryHint: .notDirectory)
    try Data("prima\n".utf8).write(to: sentinel)
    var lines: [String] = []
    let trial = try ManualTrials.eraseHistory(
      volumeClass: .externalAPFS, config: config, allowErase: true, allowVirtual: true,
      print: { lines.append($0) })

    #expect(trial.trialId == "E06-H2")
    #expect(trial.manual)
    let rep = try #require(trial.reps.first)
    #expect(rep.storeUUIDBefore != nil)
    #expect(lines.contains { $0.hasPrefix("PROVA external-apfs E06-H2 #1 ") })
    #expect(MountControl.isMountPoint(image.mountPoint.fileSystemPath))
    #expect(VolumeInspector.isReadableDirectory(root.fileSystemPath))
    #expect(!FileManager.default.fileExists(atPath: sentinel.fileSystemPath), "volume cancellato")
  }
}
