import Foundation

/// Le righe a terminale del banco, in formato fisso: ciò che il revisore osserva prova per prova.
public enum TerminalLine {
  /// Il valore stampato per un campo assente.
  public static let missing = "n/d"

  /// `PROVA <classe> <prova> #<n> k1=v1 k2=v2 …`, con i campi nell'ordine dato.
  ///
  /// Esempio: `PROVA external-exfat A1-rename #3 resourceId=perso fileId=non-disponibile`.
  /// I valori non si alterano: chi chiama non passa valori con spazi.
  public static func prova(
    volumeClass: String, trial: String, rep: Int, fields: [(String, String)]
  ) -> String {
    (["PROVA", volumeClass, trial, "#\(rep)"] + fields.map { "\($0.0)=\($0.1)" })
      .joined(separator: " ")
  }

  /// La riga di `fsbench check-volumes` per una classe:
  ///
  /// `VOLUME <classe> presente|assente uuid=<…> formato=<…> locale=<…> interno=<…> fisico=<…>
  /// archivioFSEvents=<uuid|assente> idPersistenti=<…> guardia=ok|<motivo>`
  ///
  /// `fisico` è il `VirtualOrPhysical` del disco fisico; i booleani si stampano `sì` o `no`, e un
  /// campo non letto `n/d`. `guardia` è l'ultimo campo perché il motivo può contenere spazi.
  ///
  /// - Parameters:
  ///   - guardOutcome: `ok`, oppure il motivo del rifiuto della guardia.
  ///   - present: falso se la radice della classe non è raggiungibile.
  public static func volume(
    _ facts: VolumeFacts, guard guardOutcome: String, present: Bool = true
  ) -> String {
    [
      "VOLUME",
      facts.volumeClass,
      present ? "presente" : "assente",
      "uuid=\(facts.volumeUUID ?? missing)",
      "formato=\(facts.format ?? missing)",
      "locale=\(yesNo(facts.isLocal))",
      "interno=\(yesNo(facts.isInternal))",
      "fisico=\(facts.virtualOrPhysical ?? missing)",
      "archivioFSEvents=\(facts.fsEventsStoreUUID ?? "assente")",
      "idPersistenti=\(yesNo(facts.supportsPersistentIDs))",
      "guardia=\(guardOutcome)",
    ].joined(separator: " ")
  }

  /// `sì`, `no`, oppure `n/d` per un valore non letto.
  public static func yesNo(_ value: Bool?) -> String {
    value.map { $0 ? "sì" : "no" } ?? missing
  }
}
