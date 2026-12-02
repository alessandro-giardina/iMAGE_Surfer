import Foundation

// Le righe di terminale del banco, una per evento, nella forma di § *Misura e uscita a terminale*
// del piano di US-003:
//
// - `PROVA <id> #<n> esito=ok|fallita <oracoli>`;
// - `CAMPO <chiave> prove=<n> invariato=<n>`;
// - `MALFORMATO <file> motivo="<testo>" riscritto=si|no invariato=si|no`;
// - `INTERFERENZA <modalità> <punto> <strategia> <contenuto> #<n> esito=<esito>
//   rilevata=<livello|no> perdita-silenziosa=si|no precedente=recuperata|non-recuperata|assente
//   accesso-successivo=si|no|non-pertinente`;
// - `ESITO ADR-013 <esito>`.
//
// Tutti i formattatori sono puri. Un valore con spazi, virgolette, `=` oppure vuoto si scrive fra
// virgolette doppie, così ogni riga resta analizzabile come sequenza di `chiave=valore`.

/// I formattatori delle righe di terminale del banco.
public enum TerminalLine {
  /// Il valore di `accesso-successivo` quando `nextAccessDetected` è assente, perché l'esito non è
  /// pulito e il conflitto è già stato dichiarato dalla scrittura.
  public static let notApplicable = "non-pertinente"

  /// `si` oppure `no`.
  public static func yesNo(_ value: Bool) -> String { value ? "si" : "no" }

  /// Un testo fra virgolette doppie su una sola riga: le virgolette interne diventano apici e gli
  /// a capo spazi.
  public static func quoted(_ text: String) -> String {
    let flat = text.replacingOccurrences(of: "\"", with: "'")
      .components(separatedBy: .newlines).joined(separator: " ")
    return "\"\(flat)\""
  }

  /// `text` così com'è se è una parola sola senza `=` né virgolette, altrimenti `quoted(_:)`.
  public static func token(_ text: String) -> String {
    let needsQuotes =
      text.isEmpty
      || text.contains { $0.isWhitespace || $0 == "=" || $0 == "\"" }
    return needsQuotes ? quoted(text) : text
  }

  /// Un oracolo: `<nome>=<osservato>` se è riuscito, `<nome>=<osservato>≠<atteso>` se è fallito.
  public static func oracle(_ check: Check) -> String {
    check.ok
      ? "\(check.name)=\(token(check.observed))"
      : "\(check.name)=\(token(check.observed))≠\(token(check.expected))"
  }

  /// `PROVA <id> #<n> esito=ok|fallita <oracoli>`, con gli oracoli separati da spazi.
  public static func trial(id: String, rep: RoundtripRep) -> String {
    var line = "PROVA \(id) #\(rep.rep) esito=\(rep.ok ? "ok" : "fallita")"
    for check in rep.checks {
      line += " " + oracle(check)
    }
    if !rep.pids.isEmpty {
      line += " pid=" + rep.pids.map(String.init).joined(separator: ",")
    }
    return line
  }

  /// `CAMPO <chiave> prove=<n> invariato=<n>`.
  public static func field(_ result: UnknownFieldResult) -> String {
    "CAMPO \(token(result.field)) prove=\(result.trials) invariato=\(result.survived)"
  }

  /// `MALFORMATO <file> motivo="<testo>" riscritto=si|no invariato=si|no`, con il motivo senza
  /// spazi né a capo in testa e in coda.
  public static func malformed(_ result: MalformedResult) -> String {
    "MALFORMATO \(token(result.file)) "
      + "motivo=\(quoted(result.reason.trimmingCharacters(in: .whitespacesAndNewlines))) "
      + "riscritto=\(yesNo(result.rewritten)) invariato=\(yesNo(result.unchanged))"
  }

  /// `INTERFERENZA <modalità> <punto> <strategia> <contenuto> #<n> esito=<esito>
  /// rilevata=<livello|no> perdita-silenziosa=si|no precedente=<…> accesso-successivo=<…>`.
  ///
  /// `rilevata` è il livello di `detection` (`al-controllo`, `alla-sostituzione`,
  /// `alla-verifica`), oppure `no` per `non-rilevata`; `accesso-successivo` vale
  /// `non-pertinente` quando `nextAccessDetected` è assente.
  public static func interference(cell: InterferenceCell, rep: InterferenceRep) -> String {
    let detected = rep.detection == "non-rilevata" ? "no" : rep.detection
    let nextAccess = rep.nextAccessDetected.map(yesNo) ?? notApplicable
    return
      "INTERFERENZA \(cell.mode) \(cell.point) \(cell.strategy) \(cell.content) #\(rep.rep) "
      + "esito=\(rep.outcome) rilevata=\(detected) "
      + "perdita-silenziosa=\(yesNo(rep.silentLoss)) precedente=\(rep.previousRecovered) "
      + "accesso-successivo=\(nextAccess)"
  }

  /// `ESITO ADR-013 <esito>`.
  public static func decision(_ decision: Adr013Decision) -> String {
    "ESITO ADR-013 \(decision.outcome)"
  }

  /// `MOTIVO <testo>`: un motivo della decisione su ADR-013, su una riga.
  public static func reason(_ text: String) -> String {
    "MOTIVO " + text.components(separatedBy: .newlines).joined(separator: " ")
  }
}
