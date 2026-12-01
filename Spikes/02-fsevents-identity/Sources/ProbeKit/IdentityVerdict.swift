import Foundation

/// Il verdetto di una primitiva di identità fra il campione prima e quello dopo uno scenario.
///
/// Le regole, in quest'ordine di precedenza (§ *Primitive di identità* del piano):
///
/// 1. `non-disponibile` se la primitiva era nulla **prima**, qualunque cosa valga dopo (AC-7);
/// 2. `sopravvive` se l'identificatore di risorsa è `isEqual`, oppure se il valore
///    dell'identificatore di file, di documento o di volume è uguale;
/// 3. per il bookmark, `sopravvive` se risolve al percorso atteso (standardizzato, con i link
///    simbolici risolti) **e** il file risolto ha il digest di prima;
/// 4. `perso` altrimenti, con il motivo.
///
/// `non-applicabile` non nasce qui: è lo scenario a non potersi eseguire, e lo decidono le prove.
/// Nessuna primitiva sostituisce un'altra.
public struct IdentityVerdict: Sendable, Equatable {
  public var outcome: Outcome
  /// Motivo dell'esito; `nil` solo per `sopravvive`.
  public var reason: String?

  public init(outcome: Outcome, reason: String? = nil) {
    self.outcome = outcome
    self.reason = reason
  }

  /// Il verdetto di `primitive`.
  ///
  /// - Parameters:
  ///   - expectedURL: dove il file deve trovarsi dopo lo scenario; conta solo per il bookmark.
  ///   - resolvedBookmark: la risoluzione, dopo lo scenario, del bookmark creato prima; conta solo
  ///     per il bookmark, e `nil` vale «bookmark non creato».
  public static func evaluate(
    primitive: Primitive, before: IdentitySample, after: IdentitySample, expectedURL: URL,
    resolvedBookmark: BookmarkResolution?
  ) -> IdentityVerdict {
    switch primitive {
    case .resourceId:
      guard let old = before.resourceId else { return unavailable(primitive) }
      if let new = after.resourceId, old.isEqual(new) {
        return IdentityVerdict(outcome: .sopravvive)
      }
      return different(before.resourceIdDescription, after.resourceIdDescription)
    case .fileId:
      return compare(primitive, before.fileId, after.fileId)
    case .documentId:
      return compare(primitive, before.documentId, after.documentId)
    case .volumeUuid:
      return compare(primitive, before.volumeUUID, after.volumeUUID)
    case .bookmark:
      return evaluateBookmark(
        before: before, expectedURL: expectedURL,
        resolution: resolvedBookmark ?? .unavailable("bookmark non creato"))
    }
  }

  // MARK: - Regole

  static func compare<T: Equatable>(_ primitive: Primitive, _ old: T?, _ new: T?)
    -> IdentityVerdict
  {
    guard let old else { return unavailable(primitive) }
    if let new, new == old { return IdentityVerdict(outcome: .sopravvive) }
    return different("\(old)", new.map { "\($0)" })
  }

  static func evaluateBookmark(
    before: IdentitySample, expectedURL: URL, resolution: BookmarkResolution
  ) -> IdentityVerdict {
    switch resolution {
    case .unavailable(let reason):
      return IdentityVerdict(outcome: .nonDisponibile, reason: reason)
    case .failed(let error):
      return IdentityVerdict(outcome: .perso, reason: "risoluzione fallita: \(error)")
    case .resolved(let path, let sha256):
      let resolved = VolumeGuard.canonicalPath(path)
      let expected = VolumeGuard.canonicalPath(expectedURL.fileSystemPath)
      guard resolved == expected else {
        return IdentityVerdict(
          outcome: .perso, reason: "percorso diverso: \(resolved), atteso \(expected)")
      }
      guard let sha256, sha256 == before.sha256 else {
        return IdentityVerdict(
          outcome: .perso,
          reason: "contenuto diverso: \(sha256 ?? TerminalLine.missing), "
            + "atteso \(before.sha256 ?? TerminalLine.missing)")
      }
      return IdentityVerdict(outcome: .sopravvive)
    }
  }

  static func unavailable(_ primitive: Primitive) -> IdentityVerdict {
    IdentityVerdict(
      outcome: .nonDisponibile, reason: "\(primitive.rawValue) nullo prima dello scenario")
  }

  static func different(_ old: String?, _ new: String?) -> IdentityVerdict {
    IdentityVerdict(
      outcome: .perso,
      reason: "valore diverso: \(old ?? TerminalLine.missing) → \(new ?? TerminalLine.missing)")
  }
}
