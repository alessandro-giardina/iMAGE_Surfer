import Foundation
import Testing

@testable import XMPKit

// Lo scrittore simulato sul binario reale `xmpwriter`, costruito da `swift test` (AC-2). Ogni
// prova lavora su una copia di una fixture in una directory temporanea nuova. Le due prove di
// concorrenza misurano istanti fra processi, quindi la suite è serializzata: nessuna altra prova
// di questa suite corre in parallelo e ne allunga i tempi.

@Suite("Scrittore simulato xmpwriter sul binario reale (AC-2)", .serialized)
struct XmpwriterIntegrationTests {
  /// La trattenuta del primo scrittore.
  private static let holdMs = 1500
  /// L'attesa fra il `PRONTO` del primo scrittore e l'avvio del secondo.
  private static let launchDelay: TimeInterval = 0.2
  /// L'attesa minima del secondo scrittore coordinato fra `readyAt` ed `enteredAt`.
  private static let minimumCoordinationWait: TimeInterval = 1.2
  /// La scadenza di ogni attesa di un processo figlio.
  private static let timeout: TimeInterval = 30

  /// Una copia di `fixture` in una directory temporanea nuova: la directory e il sidecar copiato.
  private func workingCopy(_ fixture: String) throws -> (directory: URL, target: URL) {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "spike03-xmpwriter-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let target = directory.appending(path: fixture, directoryHint: .notDirectory)
    try FileManager.default.copyItem(
      at: XMPPaths.fixtures.appending(path: fixture, directoryHint: .notDirectory), to: target)
    return (directory, target)
  }

  /// Avvia il binario reale `xmpwriter` senza attenderlo.
  private func launch(
    _ target: URL, _ mode: WriterMode, _ content: WriterContent, mark: String, holdMs: Int = 0
  ) throws -> RunningProcess {
    try SimulatedWriter.launch(
      executable: xmpwriterBinary, target: target, mode: mode, content: content, mark: mark,
      holdMs: holdMs)
  }

  /// Attende l'uscita di `writer`, controlla stato 0, `PRONTO` in prima riga e una sola riga JSON
  /// dopo, e restituisce il rapporto.
  private func finish(_ writer: RunningProcess) throws -> WriterReport {
    let result = writer.wait(timeout: Self.timeout)
    try #require(result.succeeded, "stato \(result.status), stderr: \(result.stderr)")
    let lines = result.stdout.split(separator: "\n", omittingEmptySubsequences: false)
    #expect(lines.count == 3, "stdout: \(result.stdout)")
    #expect(lines.first == Substring(SimulatedWriter.readyLine))
    #expect(lines.last == "")
    let report = try SimulatedWriter.report(fromStdout: result.stdout)
    #expect(report.pid == writer.pid)
    #expect(report.startedAt <= report.readyAt)
    if let enteredAt = report.enteredAt {
      // `PRONTO` precede la richiesta di coordinamento.
      #expect(report.readyAt <= enteredAt)
      #expect(enteredAt <= report.wroteAt)
    }
    #expect(report.readyAt <= report.wroteAt)
    return report
  }

  /// Il valore di `simw:Mark` nel sidecar.
  private func mark(in data: Data) throws -> String? {
    try XMPPacket(data: data).value(SimulatedWriter.markProperty, namespace: XMPNamespace.simw)
  }

  @Test("coordinata contro coordinata: il secondo attende il rilascio del primo e scrive dopo")
  func coordinatedWaitsForCoordinated() throws {
    let (directory, target) = try workingCopy(Fixtures.ignotiSidecar)
    defer { try? FileManager.default.removeItem(at: directory) }
    let original = try Data(contentsOf: target)

    let first = try launch(target, .coordinata, .conserva, mark: "A", holdMs: Self.holdMs)
    try #require(first.waitForLine(SimulatedWriter.readyLine, timeout: Self.timeout))
    Thread.sleep(forTimeInterval: Self.launchDelay)
    let second = try launch(target, .coordinata, .conserva, mark: "B")
    let reportA = try finish(first)
    let reportB = try finish(second)

    #expect(reportA.mode == "coordinata")
    #expect(reportA.content == "conserva")
    #expect(reportA.mark == "A")
    #expect(reportB.mark == "B")
    #expect(reportA.enteredAt != nil)
    let enteredB = try #require(reportB.enteredAt)
    let wait = enteredB - reportB.readyAt
    #expect(
      wait >= Self.minimumCoordinationWait,
      "B ha atteso \(wait) s fra PRONTO e l'ingresso nel blocco coordinato")
    #expect(enteredB >= reportA.wroteAt)

    // A ha letto prima e B dopo: B conserva la scrittura di A, cambia solo il marchio, e conserva
    // anche i campi sconosciuti.
    let final = try Data(contentsOf: target)
    #expect(Fixtures.sha256Hex(of: final) == reportB.writtenSha256)
    #expect(try mark(in: final) == "B")
    #expect(try UnknownFields.inventory(final) == UnknownFields.inventory(original))
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: directory.fileSystemPath)
        == [Fixtures.ignotiSidecar])
  }

  @Test("non coordinata contro coordinata: scrive durante la trattenuta e viene sovrascritta")
  func uncoordinatedWritesDuringHoldAndIsLost() throws {
    let (directory, target) = try workingCopy(Fixtures.ignotiSidecar)
    defer { try? FileManager.default.removeItem(at: directory) }

    let first = try launch(target, .coordinata, .conserva, mark: "A", holdMs: Self.holdMs)
    try #require(first.waitForLine(SimulatedWriter.readyLine, timeout: Self.timeout))
    Thread.sleep(forTimeInterval: Self.launchDelay)
    let intruder = try launch(target, .nonCoordinata, .conserva, mark: "C")
    let reportC = try finish(intruder)
    let reportA = try finish(first)

    #expect(reportC.mode == "non-coordinata")
    #expect(reportC.enteredAt == nil)
    let enteredA = try #require(reportA.enteredAt)
    // C ha scritto durante la trattenuta di A.
    #expect(reportC.wroteAt > enteredA)
    #expect(reportC.wroteAt < reportA.wroteAt)

    // A sostituisce il file con ciò che aveva letto prima: la scrittura di C è persa in silenzio.
    let final = try Data(contentsOf: target)
    #expect(Fixtures.sha256Hex(of: final) == reportA.writtenSha256)
    #expect(Fixtures.sha256Hex(of: final) != reportC.writtenSha256)
    #expect(try mark(in: final) == "A")
    let text = String(decoding: final, as: UTF8.self)
    #expect(!text.contains("Mark='C'") && !text.contains("Mark=\"C\""))
  }

  @Test("contenuto cieco: rating 5, etichetta Green, marchio, e nessun campo dell'originale")
  func blindContentReplacesEverything() throws {
    let (directory, target) = try workingCopy(Fixtures.ignotiSidecar)
    defer { try? FileManager.default.removeItem(at: directory) }

    for mode in WriterMode.allCases {
      let writer = try launch(target, mode, .cieco, mark: "D-\(mode.rawValue)")
      let report = try finish(writer)
      #expect(report.content == "cieco")
      #expect((report.enteredAt != nil) == (mode == .coordinata))

      let final = try Data(contentsOf: target)
      #expect(Fixtures.sha256Hex(of: final) == report.writtenSha256)
      let packet = try XMPPacket(data: final)
      #expect(packet.value("Rating", namespace: XMPNamespace.xmp) == "5")
      #expect(packet.value("Label", namespace: XMPNamespace.xmp) == "Green")
      #expect(try mark(in: final) == "D-\(mode.rawValue)")
      #expect(!String(decoding: final, as: UTF8.self).contains("dc:subject"))
    }
  }

  @Test("contenuto conserva su un sidecar malformato: stato 4 e nessuna scrittura")
  func malformedSidecarIsNotWritten() throws {
    let (directory, target) = try workingCopy(Fixtures.rottoSidecar)
    defer { try? FileManager.default.removeItem(at: directory) }
    let original = try Data(contentsOf: target)

    for mode in WriterMode.allCases {
      let result = try runBinary(
        xmpwriterBinary,
        SimulatedWriter.arguments(target: target, mode: mode, content: .conserva, mark: "E"),
        timeout: Self.timeout)
      #expect(result.status == SimulatedWriter.malformedStatus, "stderr: \(result.stderr)")
      #expect(result.stderr.contains("malformato"))
      #expect(!result.stdout.contains("{"))
      #expect(try Data(contentsOf: target) == original)
      #expect(
        try FileManager.default.contentsOfDirectory(atPath: directory.fileSystemPath)
          == [Fixtures.rottoSidecar])
    }
  }

  @Test(
    "uso errato: stato 2",
    arguments: [
      [String](),
      ["--target", "/nonesiste/x.xmp", "--mode", "coordinata", "--content", "conserva"],
      ["--target", "/nonesiste/x.xmp", "--mode", "a-volte", "--content", "cieco", "--mark", "F"],
      [
        "--target", "/nonesiste/x.xmp", "--mode", "coordinata", "--content", "tutto", "--mark", "F",
      ],
      [
        "--target", "/nonesiste/x.xmp", "--mode", "coordinata", "--content", "cieco", "--mark",
        "F", "--hold-ms", "-1",
      ],
      ["--target", "/nonesiste/x.xmp", "--mark"],
      ["--sconosciuta", "1"],
    ])
  func usageErrorExitsWithTwo(arguments: [String]) throws {
    let result = try runBinary(xmpwriterBinary, arguments, timeout: Self.timeout)
    #expect(result.status == SimulatedWriter.usageStatus, "stderr: \(result.stderr)")
    #expect(result.stderr.contains("uso: xmpwriter"))
    #expect(result.stdout.isEmpty)
  }

  @Test("l'uso dichiara lo scrittore generico, che non imita alcuno strumento reale")
  func helpDeclaresGenericWriter() throws {
    let result = try runBinary(xmpwriterBinary, ["--help"], timeout: Self.timeout)
    #expect(result.status == 0)
    #expect(result.stdout.contains("non imita alcuno strumento reale"))
  }
}
