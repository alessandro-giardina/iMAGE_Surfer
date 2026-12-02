import Foundation

// Giudizio del banco su un sidecar XMP: rating, scarto ed etichetta di terzi (AC-5, AC-6, AC-7).
//
// Il banco tocca **solo** `xmp:Rating`, `xmp:Label` e il proprio campo privato
// `imgsurfer:LabelBeforeReject`; non aggiorna `xmp:MetadataDate`, `xmp:CreatorTool` né altri
// campi. Lo scarto è l'etichetta `Reject`, indipendente dalle stelle. L'etichetta di terzi che lo
// scarto sostituisce si conserva nel sidecar stesso, così sopravvive alla fine del processo.
//
// Tutte le funzioni sono pure: lavorano su un `XMPPacket` in memoria.

/// Il giudizio letto da un sidecar.
public struct Judgment: Equatable, Sendable {
  /// L'etichetta che vale «da scartare», confrontata esattamente: maiuscole e minuscole distinte,
  /// nessuno spazio tolto.
  public static let rejectLabel = "Reject"

  /// Il nome della proprietà del rating, nel namespace `xmp`.
  public static let ratingProperty = "Rating"
  /// Il nome della proprietà dell'etichetta, nel namespace `xmp`.
  public static let labelProperty = "Label"
  /// Il nome del campo privato del banco, nel namespace `imgsurfer`.
  public static let labelBeforeRejectProperty = "LabelBeforeReject"

  /// L'intero di `xmp:Rating`; `nil` se è assente o non è un intero.
  public var rating: Int?
  /// Vero se e solo se `xmp:Label` vale esattamente `Reject`.
  public var rejected: Bool
  /// Il valore di `xmp:Label`, attributo o elemento.
  public var label: String?
  /// Il valore di `imgsurfer:LabelBeforeReject`: l'etichetta di terzi sostituita dallo scarto.
  public var labelBeforeReject: String?

  public init(rating: Int?, rejected: Bool, label: String?, labelBeforeReject: String?) {
    self.rating = rating
    self.rejected = rejected
    self.label = label
    self.labelBeforeReject = labelBeforeReject
  }

  /// Legge il giudizio di un pacchetto, scritto dal banco o da chiunque altro (AC-7).
  ///
  /// È «da scartare» se e solo se `xmp:Label` è **esattamente** `Reject`: `reject`, ` Reject`,
  /// `Rifiuta`, vuoto e assente valgono «non scartata».
  public static func read(_ packet: XMPPacket) -> Judgment {
    let label = packet.value(labelProperty, namespace: XMPNamespace.xmp)
    return Judgment(
      rating: packet.value(ratingProperty, namespace: XMPNamespace.xmp).flatMap { Int($0) },
      rejected: label == rejectLabel,
      label: label,
      labelBeforeReject: packet.value(labelBeforeRejectProperty, namespace: XMPNamespace.imgsurfer)
    )
  }

  /// I tre campi del giudizio, come (nome, namespace): gli unici che il banco scrive.
  public static let fields: [(name: String, namespace: String)] = [
    (ratingProperty, XMPNamespace.xmp),
    (labelProperty, XMPNamespace.xmp),
    (labelBeforeRejectProperty, XMPNamespace.imgsurfer),
  ]
}

/// Una modifica del giudizio rifiutata prima di toccare il pacchetto.
public enum JudgmentError: Error, Equatable, Sendable, CustomStringConvertible, LocalizedError {
  /// Il rating chiesto è fuori da 0…5. Il banco non scrive mai `-1`.
  case ratingOutOfRange(Int)

  public var description: String {
    switch self {
    case .ratingOutOfRange(let rating):
      "rating \(rating) fuori da \(JudgmentChange.ratingRange.lowerBound)…"
        + "\(JudgmentChange.ratingRange.upperBound)"
    }
  }

  public var errorDescription: String? { description }
}

/// Una modifica del giudizio chiesta dal banco.
public enum JudgmentChange: Equatable, Sendable {
  /// Imposta `xmp:Rating`, senza toccare l'etichetta.
  case setRating(Int)
  /// Marca lo scarto, conservando l'etichetta di terzi in `imgsurfer:LabelBeforeReject`.
  case markReject
  /// Toglie lo scarto, ripristinando l'etichetta di terzi se il sidecar la conserva.
  case unmarkReject

  /// I rating che il banco scrive.
  public static let ratingRange = 0...5

  /// Applica la modifica a `packet`, toccando solo i tre campi del giudizio.
  ///
  /// - `setRating`: `xmp:Rating` diventa il valore chiesto.
  /// - `markReject`: se `xmp:Label` esiste ed è diverso da `Reject`, il suo valore va in
  ///   `imgsurfer:LabelBeforeReject`; poi `xmp:Label` diventa `Reject`. Se `xmp:Label` è assente,
  ///   un `LabelBeforeReject` residuo si rimuove, perché prima dello scarto non c'era etichetta.
  ///   Se è già `Reject`, il pacchetto resta com'è. `xmp:Rating` non si tocca.
  /// - `unmarkReject`: se `xmp:Label` è `Reject`, con `LabelBeforeReject` presente l'etichetta
  ///   torna a quel valore e il campo privato si rimuove, altrimenti si rimuove `xmp:Label`. Se
  ///   `xmp:Label` non è `Reject`, perché qualcuno l'ha già cambiata, l'etichetta resta com'è e si
  ///   rimuove solo un `LabelBeforeReject` residuo.
  ///
  /// - Throws: `JudgmentError.ratingOutOfRange` per un rating fuori da 0…5, senza modificare
  ///   `packet`.
  public func apply(to packet: inout XMPPacket) throws(JudgmentError) {
    let xmp = XMPNamespace.xmp
    let imgsurfer = XMPNamespace.imgsurfer
    let label = packet.value(Judgment.labelProperty, namespace: xmp)
    let before = packet.value(Judgment.labelBeforeRejectProperty, namespace: imgsurfer)

    switch self {
    case .setRating(let rating):
      guard Self.ratingRange.contains(rating) else { throw .ratingOutOfRange(rating) }
      packet.set(Judgment.ratingProperty, namespace: xmp, value: String(rating))

    case .markReject:
      switch label {
      case Judgment.rejectLabel?:
        return
      case let thirdParty?:
        packet.set(Judgment.labelBeforeRejectProperty, namespace: imgsurfer, value: thirdParty)
      case nil:
        if before != nil {
          packet.remove(Judgment.labelBeforeRejectProperty, namespace: imgsurfer)
        }
      }
      packet.set(Judgment.labelProperty, namespace: xmp, value: Judgment.rejectLabel)

    case .unmarkReject:
      if label == Judgment.rejectLabel {
        if let before {
          packet.set(Judgment.labelProperty, namespace: xmp, value: before)
        } else {
          packet.remove(Judgment.labelProperty, namespace: xmp)
        }
      }
      if before != nil {
        packet.remove(Judgment.labelBeforeRejectProperty, namespace: imgsurfer)
      }
    }
  }
}

/// Vero se `a` e `b` hanno gli stessi valori nei tre campi del giudizio: `xmp:Rating`,
/// `xmp:Label` e `imgsurfer:LabelBeforeReject`, confrontati come testo.
///
/// La usa il controllo della versione del protocollo di scrittura: un cambiamento dei soli campi
/// non posseduti dal banco si ribasa, un cambiamento di questi tre è un conflitto.
public func judgmentFieldsEqual(_ a: XMPPacket, _ b: XMPPacket) -> Bool {
  Judgment.fields.allSatisfy { field in
    a.value(field.name, namespace: field.namespace)
      == b.value(field.name, namespace: field.namespace)
  }
}
