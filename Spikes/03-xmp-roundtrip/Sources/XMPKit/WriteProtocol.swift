import Darwin
import Foundation

// Protocollo di scrittura coordinato del sidecar (ADR-013), con due strategie di sostituzione e
// quattro ganci nella finestra di scrittura (AC-9, AC-10, AC-11).
//
// `SidecarWriter.write` segue alla lettera § *Protocollo di scrittura* del piano di US-003:
//
// 1. lettura iniziale, fuori dal coordinamento: un sidecar malformato dà `malformato` e il
//    protocollo finisce, senza coordinamento, copie né temporanei;
// 2. gancio P1;
// 3. `NSFileCoordinator(filePresenter: nil)`, `coordinate(writingItemAt:options: .forReplacing)`:
//    controllo della versione, copia della versione precedente in `<stato>/precedenti/`, gancio
//    P2, temporaneo con `O_EXCL` e `fsync`, sostituzione `rename` o `swap`, gancio P3, verifica;
// 4. uscita dal blocco, gancio P4;
// 5. con esito pulito la copia della versione precedente si elimina; con ogni altro esito resta.
//
// Un conflitto è sempre dichiarato, mai risolto in silenzio. Il file immagine non si scrive mai e
// nessuna copia finisce nella cartella delle immagini. Il banco non registra alcun
// `NSFilePresenter`. Un errore di sistema inatteso è un errore del banco, non un esito:
// `fatalError` con il messaggio e l'`errno`.

// MARK: - Tipi pubblici

/// La strategia di sostituzione del sidecar.
public enum ReplaceStrategy: String, CaseIterable, Codable, Sendable {
  /// `rename(2)` del temporaneo sul sidecar: il protocollo come lo scrive ADR-013.
  case rename
  /// `renamex_np(tmp, sidecar, RENAME_SWAP)`, oppure `RENAME_EXCL` se il sidecar non esisteva: la
  /// variante candidata, che rende ispezionabile il file uscito.
  case swap
}

/// I quattro punti della finestra di scrittura in cui un gancio può far entrare un intruso.
public enum WritePoint: String, CaseIterable, Codable, Sendable {
  /// Dopo la lettura iniziale, prima di chiedere il coordinamento.
  case beforeCheck = "P1-prima-del-controllo"
  /// Dentro il blocco coordinato, dopo il controllo della versione e la copia precedente.
  case betweenCheckAndReplace = "P2-fra-controllo-e-sostituzione"
  /// Dentro il blocco coordinato, dopo la sostituzione e prima della verifica.
  case betweenReplaceAndVerify = "P3-fra-sostituzione-e-verifica"
  /// Fuori dal blocco coordinato, dopo la verifica e prima di eliminare la copia precedente.
  case afterVerify = "P4-dopo-la-verifica"
}

/// I ganci del protocollo: `at` è chiamato, in modo sincrono, a ciascuno dei quattro punti
/// raggiunti. Un protocollo che finisce prima (malformato, conflitto) non raggiunge P2 e P3.
public struct WriteHooks {
  public var at: (WritePoint) -> Void

  public init(at: @escaping (WritePoint) -> Void = { _ in }) {
    self.at = at
  }

  /// Nessun gancio.
  public static var none: WriteHooks { WriteHooks() }
}

/// L'esito di una scrittura.
public enum WriteOutcome: String, CaseIterable, Codable, Sendable {
  /// Versione osservata uguale a quella nota, sostituzione e verifica senza interferenze.
  case written = "scritto"
  /// Versione osservata diversa da quella nota ma con gli stessi campi del giudizio: la modifica
  /// si è applicata sopra la versione osservata, senza conflitto.
  case rebased = "ribasato"
  /// Campi del giudizio cambiati fra la versione nota e quella osservata: nessuna scrittura.
  case conflictAtCheck = "conflitto-al-controllo"
  /// Il file uscito dallo scambio differisce dalla versione osservata, oppure il sidecar è
  /// comparso fra controllo e sostituzione (`EEXIST` con `RENAME_EXCL`).
  case interferenceAtReplace = "interferenza-alla-sostituzione"
  /// Il sidecar riletto dopo la sostituzione differisce da quello scritto.
  case interferenceAtVerify = "interferenza-alla-verifica"
  /// Il sidecar, alla lettura iniziale o al controllo, non si analizza: nessuna scrittura.
  case malformed = "malformato"

  /// Vero per `scritto` e `ribasato`.
  public var isClean: Bool { self == .written || self == .rebased }
}

/// Il resoconto completo di una scrittura. Gli istanti sono secondi dall'epoca; i digest sono
/// SHA-256 esadecimali minuscoli.
public struct WriteRecord: Codable, Sendable, Equatable {
  public var outcome: WriteOutcome
  /// Il motivo, per ogni esito diverso da `scritto`.
  public var reason: String?
  /// Otto caratteri esadecimali minuscoli: nomi del temporaneo, della copia e dell'intruso.
  public var writeId: String
  public var strategy: ReplaceStrategy
  /// La versione che il chiamante ha letto quando ha deciso il giudizio; `nil` se il sidecar non
  /// esisteva.
  public var knownDigest: String?
  /// La versione osservata al controllo, o alla lettura iniziale per `malformato` a quel passo;
  /// `nil` se il sidecar non esisteva o il controllo non è stato raggiunto.
  public var observedDigest: String?
  /// I byte nuovi scritti nel temporaneo; `nil` se nessun temporaneo è stato scritto.
  public var writtenDigest: String?
  /// Il file uscito dallo scambio (`swap` su un sidecar esistente); altrimenti `nil`.
  public var swappedOutDigest: String?
  /// La copia della versione precedente, se esiste ancora: con esito pulito è eliminata e vale
  /// `nil`.
  public var backupPath: String?
  /// Ingresso nel blocco coordinato.
  public var enteredAt: Double?
  /// Rilascio del blocco coordinato.
  public var releasedAt: Double?

  public init(
    outcome: WriteOutcome, reason: String? = nil, writeId: String, strategy: ReplaceStrategy,
    knownDigest: String? = nil, observedDigest: String? = nil, writtenDigest: String? = nil,
    swappedOutDigest: String? = nil, backupPath: String? = nil, enteredAt: Double? = nil,
    releasedAt: Double? = nil
  ) {
    self.outcome = outcome
    self.reason = reason
    self.writeId = writeId
    self.strategy = strategy
    self.knownDigest = knownDigest
    self.observedDigest = observedDigest
    self.writtenDigest = writtenDigest
    self.swappedOutDigest = swappedOutDigest
    self.backupPath = backupPath
    self.enteredAt = enteredAt
    self.releasedAt = releasedAt
  }
}

// MARK: - Scrittore

/// Lo scrittore del sidecar del banco.
public enum SidecarWriter {
  /// Sottodirectory di `stateDirectory` con le copie temporanee della versione precedente.
  public static let backupDirectoryName = "precedenti"
  /// Sottodirectory di `stateDirectory` con i file usciti da uno scambio interferito.
  public static let intruderDirectoryName = "intrusi"

  /// Il prefisso del temporaneo di `sidecar`, senza `writeId`: `.<nome-sidecar>.tmp-`.
  public static func temporaryPrefix(for sidecar: URL) -> String {
    ".\(sidecar.lastPathComponent).tmp-"
  }

  /// Un nuovo `writeId`: otto caratteri esadecimali minuscoli da un UUID.
  public static func makeWriteId() -> String {
    String(UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(8))
  }

  /// Registra `change` nel sidecar di `image` secondo il protocollo di scrittura.
  ///
  /// - Parameters:
  ///   - change: la modifica del giudizio. Un rating fuori da 0…5 è un errore del chiamante.
  ///   - image: l'immagine, mai scritta; il sidecar è `SidecarNaming.sidecarURL(for:)`.
  ///   - knownDigest: SHA-256 della versione del sidecar letta dal chiamante quando ha deciso il
  ///     giudizio, `nil` se il sidecar non esisteva.
  ///   - strategy: la strategia di sostituzione.
  ///   - stateDirectory: la directory dello stato del banco, fuori dalla cartella delle immagini;
  ///     `precedenti/` e `intrusi/` vi si creano alla prima necessità.
  ///   - hooks: i ganci P1…P4, chiamati in modo sincrono.
  public static func write(
    change: JudgmentChange, image: URL, knownDigest: String?, strategy: ReplaceStrategy,
    stateDirectory: URL, hooks: WriteHooks = .none
  ) -> WriteRecord {
    if case .setRating(let rating) = change, !JudgmentChange.ratingRange.contains(rating) {
      fatalError("SidecarWriter: \(JudgmentError.ratingOutOfRange(rating).description)")
    }
    let sidecar = SidecarNaming.sidecarURL(for: image)
    let sidecarName = sidecar.lastPathComponent
    let writeId = makeWriteId()
    var record = WriteRecord(
      outcome: .written, writeId: writeId, strategy: strategy, knownDigest: knownDigest)

    // 1. Lettura iniziale, fuori dal coordinamento.
    let initial = readIfPresent(sidecar)
    var initialPacket: XMPPacket?
    if let initial {
      do {
        initialPacket = try XMPPacket(data: initial)
      } catch {
        record.outcome = .malformed
        record.reason = error.reason
        record.observedDigest = Fixtures.sha256Hex(of: initial)
        return record
      }
    }
    // La versione nota, per il confronto dei campi del giudizio: la lettura iniziale se coincide
    // con `knownDigest`, l'assenza se `knownDigest` è `nil`, altrimenti non disponibile.
    let known: KnownVersion =
      if knownDigest == nil {
        .absent
      } else if let initial, let initialPacket, Fixtures.sha256Hex(of: initial) == knownDigest {
        .packet(initialPacket)
      } else {
        .unavailable
      }

    // 2. Gancio P1.
    hooks.at(.beforeCheck)

    // 3. Blocco coordinato.
    var coordinationError: NSError?
    NSFileCoordinator(filePresenter: nil).coordinate(
      writingItemAt: sidecar, options: .forReplacing, error: &coordinationError
    ) { _ in
      record.enteredAt = Date().timeIntervalSince1970
      defer { record.releasedAt = Date().timeIntervalSince1970 }
      coordinatedWrite(
        change: change, sidecar: sidecar, known: known, strategy: strategy,
        stateDirectory: stateDirectory, hooks: hooks, record: &record)
    }
    if let coordinationError {
      fatalError(
        "SidecarWriter: coordinamento di \(sidecarName) fallito: "
          + "\(coordinationError.localizedDescription) (\(coordinationError.code))")
    }

    // 4. Gancio P4, fuori dal blocco.
    hooks.at(.afterVerify)

    // 5. Con esito pulito la copia della versione precedente, temporanea, si elimina.
    if record.outcome.isClean, let backupPath = record.backupPath {
      removeFile(backupPath)
      record.backupPath = nil
    }
    return record
  }

  // MARK: Passi dentro il blocco coordinato

  /// La versione nota del sidecar, per il controllo della versione.
  private enum KnownVersion {
    /// Il chiamante ha letto un sidecar assente: nessun campo del giudizio.
    case absent
    /// La lettura iniziale, il cui digest coincide con `knownDigest`.
    case packet(XMPPacket)
    /// `knownDigest` non coincide con la lettura iniziale: i suoi campi non sono noti.
    case unavailable
  }

  /// I passi 3.1…3.7 del protocollo, eseguiti dentro il blocco coordinato.
  private static func coordinatedWrite(
    change: JudgmentChange, sidecar: URL, known: KnownVersion, strategy: ReplaceStrategy,
    stateDirectory: URL, hooks: WriteHooks, record: inout WriteRecord
  ) {
    let sidecarName = sidecar.lastPathComponent
    let writeId = record.writeId

    // 3.1 Controllo della versione.
    let observed = readIfPresent(sidecar)
    let observedDigest = observed.map(Fixtures.sha256Hex(of:))
    record.observedDigest = observedDigest
    var observedPacket: XMPPacket?
    if let observed {
      do {
        observedPacket = try XMPPacket(data: observed)
      } catch {
        record.outcome = .malformed
        record.reason = error.reason
        return
      }
    }
    if observedDigest != record.knownDigest {
      switch known {
      case .unavailable:
        record.outcome = .conflictAtCheck
        record.reason =
          "versione nota \(record.knownDigest ?? "assente") diversa dalla lettura iniziale: "
          + "campi del giudizio non confrontabili"
        return
      case .absent, .packet:
        let knownPacket: XMPPacket? =
          if case .packet(let packet) = known { packet } else { nil }
        let differences = judgmentDifferences(knownPacket, observedPacket)
        if differences.isEmpty {
          record.outcome = .rebased
          record.reason =
            "versione osservata \(observedDigest ?? "assente") diversa dalla nota "
            + "\(record.knownDigest ?? "assente"), campi del giudizio invariati"
        } else {
          record.outcome = .conflictAtCheck
          record.reason =
            "campi del giudizio cambiati dopo la lettura: "
            + differences.joined(separator: ", ")
          return
        }
      }
    }

    var packet: XMPPacket
    if let observedPacket {
      packet = observedPacket
    } else if case .setRating(let rating) = change {
      packet = XMPPacket.minimal(rating: rating)
    } else {
      packet = XMPPacket.minimal(rating: nil)
    }
    do {
      try change.apply(to: &packet)
    } catch {
      fatalError("SidecarWriter: \(error.description)")
    }
    let newBytes = packet.serialized()

    // 3.2 Conservazione temporanea della versione precedente, fuori dalla cartella delle immagini.
    if let observed {
      let backupDirectory = stateDirectory.appending(
        path: backupDirectoryName, directoryHint: .isDirectory)
      createDirectory(backupDirectory)
      let backup = backupDirectory.appending(
        path: "\(sidecarName).\(writeId)", directoryHint: .notDirectory)
      writeNewFile(backup.fileSystemPath, observed)
      record.backupPath = backup.fileSystemPath
    }

    // 3.3 Gancio P2.
    hooks.at(.betweenCheckAndReplace)

    // 3.4 Temporaneo nella stessa cartella, con `O_EXCL` e `fsync`.
    let temporary = sidecar.deletingLastPathComponent()
      .appending(path: temporaryPrefix(for: sidecar) + writeId, directoryHint: .notDirectory)
    writeNewFile(temporary.fileSystemPath, newBytes)
    let writtenDigest = Fixtures.sha256Hex(of: newBytes)
    record.writtenDigest = writtenDigest

    // 3.5 Sostituzione.
    switch strategy {
    case .rename:
      guard rename(temporary.fileSystemPath, sidecar.fileSystemPath) == 0 else {
        systemFailure("rename di \(temporary.lastPathComponent) su \(sidecarName)")
      }
    case .swap:
      if observed != nil {
        guard
          renamex_np(temporary.fileSystemPath, sidecar.fileSystemPath, UInt32(RENAME_SWAP)) == 0
        else {
          systemFailure(
            "renamex_np RENAME_SWAP di \(temporary.lastPathComponent) su \(sidecarName)")
        }
        // Il file uscito è ora al percorso del temporaneo.
        guard let swappedOut = readIfPresent(temporary) else {
          fatalError(
            "SidecarWriter: file uscito dallo scambio assente: \(temporary.fileSystemPath)")
        }
        let swappedOutDigest = Fixtures.sha256Hex(of: swappedOut)
        record.swappedOutDigest = swappedOutDigest
        if swappedOutDigest != observedDigest {
          let intruderDirectory = stateDirectory.appending(
            path: intruderDirectoryName, directoryHint: .isDirectory)
          createDirectory(intruderDirectory)
          let intruder = intruderDirectory.appending(
            path: "\(sidecarName).\(writeId)", directoryHint: .notDirectory)
          guard rename(temporary.fileSystemPath, intruder.fileSystemPath) == 0 else {
            systemFailure("spostamento del file uscito in \(intruder.fileSystemPath)")
          }
          setInterference(
            .interferenceAtReplace,
            reason:
              "il file uscito dallo scambio ha sha256 \(swappedOutDigest), il controllo aveva "
              + "osservato \(observedDigest ?? "assente")",
            in: &record)
        } else {
          removeFile(temporary.fileSystemPath)
        }
      } else if renamex_np(temporary.fileSystemPath, sidecar.fileSystemPath, UInt32(RENAME_EXCL))
        != 0
      {
        guard errno == EEXIST else {
          systemFailure(
            "renamex_np RENAME_EXCL di \(temporary.lastPathComponent) su \(sidecarName)")
        }
        // Il nuovo sidecar non è stato scritto: il temporaneo, solo nostro, si rimuove.
        removeFile(temporary.fileSystemPath)
        setInterference(
          .interferenceAtReplace,
          reason: "EEXIST: \(sidecarName) è comparso fra il controllo e la sostituzione",
          in: &record)
      }
    }

    // 3.6 Gancio P3.
    hooks.at(.betweenReplaceAndVerify)

    // 3.7 Verifica dopo la sostituzione.
    let verifiedDigest = readIfPresent(sidecar).map(Fixtures.sha256Hex(of:))
    if verifiedDigest != writtenDigest {
      setInterference(
        .interferenceAtVerify,
        reason:
          "il sidecar riletto ha sha256 \(verifiedDigest ?? "assente"), il banco ha scritto "
          + writtenDigest,
        in: &record)
    }
  }

  /// Registra un'interferenza, se l'esito è ancora pulito: vale il primo livello che la rileva.
  private static func setInterference(
    _ outcome: WriteOutcome, reason: String, in record: inout WriteRecord
  ) {
    guard record.outcome.isClean else { return }
    record.outcome = outcome
    record.reason = reason
  }

  /// I campi del giudizio che differiscono fra `known` e `observed` (`nil` vale un sidecar
  /// assente, senza alcun campo), nella forma `xmp:Rating 2 → 5`.
  private static func judgmentDifferences(_ known: XMPPacket?, _ observed: XMPPacket?) -> [String] {
    if let known, let observed, judgmentFieldsEqual(known, observed) { return [] }
    return Judgment.fields.compactMap { field in
      let before = known?.value(field.name, namespace: field.namespace)
      let after = observed?.value(field.name, namespace: field.namespace)
      guard before != after else { return nil }
      let prefix = XMPNamespace.preferredPrefix(for: field.namespace)
      return "\(prefix):\(field.name) \(before ?? "assente") → \(after ?? "assente")"
    }
  }

  // MARK: File system

  /// I byte di `url`, oppure `nil` se il file non esiste.
  static func readIfPresent(_ url: URL) -> Data? {
    let path = url.fileSystemPath
    let descriptor = open(path, O_RDONLY)
    guard descriptor >= 0 else {
      if errno == ENOENT { return nil }
      systemFailure("apertura in lettura di \(path)")
    }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    do {
      return try handle.readToEnd() ?? Data()
    } catch {
      fatalError("SidecarWriter: lettura di \(path) fallita: \(error.localizedDescription)")
    }
  }

  /// Crea `path` con `O_WRONLY | O_CREAT | O_EXCL` e permessi `0o644`, vi scrive `data`, esegue
  /// `fsync` e lo chiude.
  private static func writeNewFile(_ path: String, _ data: Data) {
    let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
    guard descriptor >= 0 else { systemFailure("creazione esclusiva di \(path)") }
    data.withUnsafeBytes { buffer in
      var offset = 0
      while offset < buffer.count {
        let written = Darwin.write(descriptor, buffer.baseAddress! + offset, buffer.count - offset)
        guard written >= 0 else {
          if errno == EINTR { continue }
          systemFailure("scrittura di \(path)")
        }
        offset += written
      }
    }
    guard fsync(descriptor) == 0 else { systemFailure("fsync di \(path)") }
    guard close(descriptor) == 0 else { systemFailure("chiusura di \(path)") }
  }

  /// Crea `url` e le directory che lo contengono, se mancano.
  private static func createDirectory(_ url: URL) {
    do {
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    } catch {
      fatalError(
        "SidecarWriter: creazione di \(url.fileSystemPath) fallita: \(error.localizedDescription)")
    }
  }

  /// Rimuove il file `path`.
  private static func removeFile(_ path: String) {
    guard unlink(path) == 0 else { systemFailure("rimozione di \(path)") }
  }

  /// Un errore di sistema inatteso: un errore del banco, non un esito.
  /// `errno` si legge prima di costruire il messaggio, che potrebbe cambiarlo.
  private static func systemFailure(_ action: @autoclosure () -> String) -> Never {
    let code = errno
    fatalError(
      "SidecarWriter: \(action()) fallita: \(String(cString: strerror(code))) (errno \(code))")
  }
}
