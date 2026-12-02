import Foundation

// Pacchetto XMP conservativo del banco, senza librerie di terzi (NFR-S8).
//
// `XMPPacket` analizza un sidecar con `XMLDocument` di Foundation e l'opzione `.nodePreserveAll`,
// che conserva proprietà, strutture, commenti e le istruzioni `<?xpacket?>`. La sonda di baseline
// ha mostrato due difetti di forma, corretti dal serializzatore sui soli bordi del pacchetto:
//
// - `XMLDocument` **aggiunge** `<?xml version="1.0"?>` in testa: la dichiarazione si toglie se il
//   sorgente non l'aveva;
// - `XMLDocument` **perde** il riempimento fra `</x:xmpmeta>` e `<?xpacket end`: si reinserisce
//   quello originale, letto dal sorgente.
//
// Il resto del testo viene da `XMLDocument`, e ciò che ne esce davvero è misurato da AC-8 con
// l'inventario dei campi sconosciuti (`UnknownFields`). Le proprietà aggiunte dal banco escono
// fra apici singoli, come le serializza `XMLDocument`: è XML valido e la rilettura lo accetta.
//
// Tutte le funzioni sono pure: nessuna lettura né scrittura su disco.

// MARK: - Namespace

/// I namespace che il banco legge o scrive.
public enum XMPNamespace {
  /// `xmp:Rating`, `xmp:Label`.
  public static let xmp = "http://ns.adobe.com/xap/1.0/"
  /// `rdf:RDF`, `rdf:Description`, `rdf:about`.
  public static let rdf = "http://www.w3.org/1999/02/22-rdf-syntax-ns#"
  /// `x:xmpmeta`, `x:xmptk`.
  public static let x = "adobe:ns:meta/"
  /// Il campo privato del banco, `imgsurfer:LabelBeforeReject`. È un dominio riservato, e quindi
  /// dichiaratamente un segnaposto: il namespace del prodotto si decide con il pacchetto `Sidecar`.
  public static let imgsurfer = "http://example.com/ns/image-surfer-spike/1.0/"
  /// Il marchio dello scrittore simulato, `simw:Mark`.
  public static let simw = "http://example.com/ns/scrittore-simulato/1.0/"

  /// I namespace posseduti dal banco e dallo scrittore simulato: le loro proprietà e le loro
  /// dichiarazioni non sono campi sconosciuti (`UnknownFields`).
  public static let owned = [imgsurfer, simw]

  /// Il prefisso con cui il banco dichiara `namespace` quando il documento non lo dichiara.
  public static func preferredPrefix(for namespace: String) -> String {
    switch namespace {
    case xmp: "xmp"
    case rdf: "rdf"
    case x: "x"
    case imgsurfer: "imgsurfer"
    case simw: "simw"
    default: "ns"
    }
  }
}

// MARK: - Errore di analisi

/// Un sidecar che il banco rifiuta di analizzare, e quindi di riscrivere (AC-9).
///
/// `reason` è il `localizedDescription` dell'errore di `XMLDocument`, oppure una frase del banco
/// quando l'XML è ben formato ma manca `rdf:RDF` o non c'è alcun `rdf:Description`.
public struct XMPParseError: Error, Equatable, Sendable, CustomStringConvertible, LocalizedError {
  public let reason: String

  public init(reason: String) {
    self.reason = reason
  }

  public var description: String { reason }
  public var errorDescription: String? { reason }
}

// MARK: - Pacchetto

/// Un pacchetto XMP analizzato, modificabile solo nelle proprietà che il chiamante nomina.
///
/// Ha semantica di valore: il documento `XMLDocument` sottostante si copia alla prima modifica di
/// un pacchetto condiviso.
public struct XMPPacket {
  /// Il documento, in una scatola Swift per poterne verificare l'unicità prima di modificarlo.
  private final class Storage {
    let document: XMLDocument

    init(_ document: XMLDocument) {
      self.document = document
    }
  }

  private var storage: Storage

  /// Vero se il sorgente iniziava con `<?xml`: altrimenti `serialized()` toglie la dichiarazione
  /// che `XMLDocument` aggiunge.
  public let hasXMLDeclaration: Bool

  /// Il riempimento del sorgente, cioè il testo fra `</x:xmpmeta>` e `<?xpacket end`, che
  /// `serialized()` reinserisce; `nil` se il sorgente non ha `<?xpacket end`.
  public let padding: String?

  /// Il documento analizzato, in sola lettura per gli altri file del modulo.
  var document: XMLDocument { storage.document }

  /// Analizza un sidecar.
  ///
  /// - Throws: `XMPParseError` se l'XML è malformato, se manca `rdf:RDF` o se `rdf:RDF` non ha
  ///   alcun `rdf:Description`.
  public init(data: Data) throws(XMPParseError) {
    let document: XMLDocument
    do {
      document = try XMLDocument(data: data, options: [.nodePreserveAll])
    } catch {
      throw XMPParseError(reason: (error as NSError).localizedDescription)
    }
    guard let rdf = Self.rdfElement(in: document) else {
      throw XMPParseError(reason: "manca rdf:RDF")
    }
    guard !Self.descriptions(of: rdf).isEmpty else {
      throw XMPParseError(reason: "rdf:RDF non contiene alcun rdf:Description")
    }
    let text = String(decoding: data, as: UTF8.self)
    var head = Substring(text)
    if head.first == "\u{FEFF}" { head = head.dropFirst() }
    self.storage = Storage(document)
    self.hasXMLDeclaration = head.hasPrefix("<?xml")
    self.padding = Self.padding(in: text)
  }

  // MARK: Modello minimo

  /// Spazi di riempimento del modello minimo: 2 KB.
  public static let minimalPaddingSpaces = 2048
  /// Lunghezza delle righe di riempimento del modello minimo.
  public static let minimalPaddingLineLength = 100

  /// Il riempimento del modello minimo: 2048 spazi in righe da 100, fra due a capo.
  static var minimalPadding: String {
    let full = minimalPaddingSpaces / minimalPaddingLineLength
    let rest = minimalPaddingSpaces % minimalPaddingLineLength
    var lines = Array(
      repeating: String(repeating: " ", count: minimalPaddingLineLength), count: full)
    if rest > 0 { lines.append(String(repeating: " ", count: rest)) }
    return "\n" + lines.joined(separator: "\n") + "\n"
  }

  /// Il modello minimo di un sidecar assente: `<?xpacket begin?>`, `x:xmpmeta`, `rdf:RDF`, un
  /// `rdf:Description rdf:about=""` con `xmp:Rating` (se `rating` non è `nil`), 2 KB di
  /// riempimento e `<?xpacket end="w"?>`.
  ///
  /// Il valore di `rating` non è controllato qui: lo controlla `JudgmentChange.setRating`.
  public static func minimal(rating: Int?) -> XMPPacket {
    let ratingAttribute = rating.map { "\n    xmp:Rating=\"\($0)\"" } ?? ""
    let text =
      "<?xpacket begin=\"\u{FEFF}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>\n"
      + "<x:xmpmeta xmlns:x=\"\(XMPNamespace.x)\">\n"
      + " <rdf:RDF xmlns:rdf=\"\(XMPNamespace.rdf)\">\n"
      + "  <rdf:Description rdf:about=\"\"\n"
      + "    xmlns:xmp=\"\(XMPNamespace.xmp)\"\(ratingAttribute)/>\n"
      + " </rdf:RDF>\n"
      + "</x:xmpmeta>"
      + minimalPadding
      + "<?xpacket end=\"w\"?>"
    do {
      return try XMPPacket(data: Data(text.utf8))
    } catch {
      fatalError("modello minimo non analizzabile: \(error.reason)")
    }
  }

  // MARK: Lettura

  /// Il valore di una proprietà semplice, letta come attributo o come elemento senza figli
  /// elemento, su qualunque `rdf:Description`, in ordine di documento; `nil` se è assente.
  public func value(_ name: String, namespace: String) -> String? {
    guard let occurrence = firstOccurrence(name, namespace: namespace) else { return nil }
    return occurrence.stringValue ?? ""
  }

  // MARK: Modifica

  /// Imposta una proprietà semplice.
  ///
  /// Una proprietà presente si modifica nella forma in cui si trova, attributo o elemento. Una
  /// proprietà assente si aggiunge come attributo sul primo `rdf:Description` che ha in vista il
  /// suo namespace, altrimenti sul primo che ha in vista il namespace `xmp`, altrimenti sul primo
  /// `rdf:Description`, aggiungendo la dichiarazione quando manca.
  public mutating func set(_ name: String, namespace: String, value: String) {
    makeUnique()
    if let occurrence = firstOccurrence(name, namespace: namespace) {
      occurrence.stringValue = value
      return
    }
    let descriptions = descriptionElements
    let target =
      descriptions.first { Self.prefix(for: namespace, in: $0) != nil }
      ?? descriptions.first { Self.prefix(for: XMPNamespace.xmp, in: $0) != nil }
      ?? descriptions[0]
    let prefix = Self.prefix(for: namespace, in: target) ?? Self.declare(namespace, on: target)
    let attribute =
      XMLNode.attribute(withName: "\(prefix):\(name)", uri: namespace, stringValue: value)
      as! XMLNode
    target.addAttribute(attribute)
  }

  /// Rimuove ogni occorrenza di una proprietà, attributo o elemento, da ogni `rdf:Description`.
  ///
  /// Con un elemento si rimuove anche il testo di soli spazi che lo precede, così il documento
  /// non conserva una riga vuota al suo posto.
  public mutating func remove(_ name: String, namespace: String) {
    makeUnique()
    for description in descriptionElements {
      if let attribute = description.attribute(forLocalName: name, uri: namespace),
        let qualifiedName = attribute.name
      {
        description.removeAttribute(forName: qualifiedName)
      }
      for element in description.elements(forLocalName: name, uri: namespace) {
        let index = element.index
        if index > 0, let previous = description.child(at: index - 1), previous.kind == .text,
          (previous.stringValue ?? "").allSatisfy(\.isWhitespace)
        {
          description.removeChild(at: index - 1)
        }
        element.detach()
      }
    }
  }

  // MARK: Serializzazione

  /// I byte del pacchetto: `xmlData(options: [.nodePreserveAll])` con le due correzioni di bordo.
  ///
  /// - toglie la dichiarazione XML se il sorgente non l'aveva;
  /// - reinserisce il riempimento originale subito prima di `<?xpacket end`, al posto degli
  ///   eventuali spazi che `XMLDocument` vi lascia.
  public func serialized() -> Data {
    var text = String(decoding: document.xmlData(options: [.nodePreserveAll]), as: UTF8.self)
    if !hasXMLDeclaration, text.hasPrefix("<?xml"), let end = text.range(of: "?>") {
      var cut = end.upperBound
      if cut < text.endIndex, text[cut] == "\n" { cut = text.index(after: cut) }
      text.removeSubrange(text.startIndex..<cut)
    }
    if let padding, let end = text.range(of: "<?xpacket end", options: .backwards) {
      var start = end.lowerBound
      while start > text.startIndex, text[text.index(before: start)].isWhitespace {
        start = text.index(before: start)
      }
      text.replaceSubrange(start..<end.lowerBound, with: padding)
    }
    return Data(text.utf8)
  }

  // MARK: Struttura

  /// I `rdf:Description` figli diretti di `rdf:RDF`, in ordine di documento.
  var descriptionElements: [XMLElement] {
    guard let rdf = Self.rdfElement(in: document) else { return [] }
    return Self.descriptions(of: rdf)
  }

  /// Il primo `rdf:RDF` del documento, in ordine di documento.
  static func rdfElement(in document: XMLDocument) -> XMLElement? {
    guard let root = document.rootElement() else { return nil }
    var stack = [root]
    while !stack.isEmpty {
      let element = stack.removeFirst()
      if element.localName == "RDF", element.uri == XMPNamespace.rdf { return element }
      stack.insert(contentsOf: element.children?.compactMap { $0 as? XMLElement } ?? [], at: 0)
    }
    return nil
  }

  /// I `rdf:Description` figli diretti di `rdf`.
  static func descriptions(of rdf: XMLElement) -> [XMLElement] {
    rdf.elements(forLocalName: "Description", uri: XMPNamespace.rdf)
  }

  /// La prima occorrenza di una proprietà semplice: per ogni `rdf:Description`, prima l'attributo
  /// e poi l'elemento senza figli elemento.
  private func firstOccurrence(_ name: String, namespace: String) -> XMLNode? {
    for description in descriptionElements {
      if let attribute = description.attribute(forLocalName: name, uri: namespace) {
        return attribute
      }
      if let element = description.elements(forLocalName: name, uri: namespace).first(where: {
        $0.children?.contains { $0.kind == .element } != true
      }) {
        return element
      }
    }
    return nil
  }

  /// Il prefisso con cui `namespace` è in vista su `element`, se ce n'è uno non vuoto: gli
  /// attributi non possono usare il namespace predefinito.
  private static func prefix(for namespace: String, in element: XMLElement) -> String? {
    guard let prefix = element.resolvePrefix(forNamespaceURI: namespace), !prefix.isEmpty else {
      return nil
    }
    return prefix
  }

  /// Dichiara `namespace` su `element` con il prefisso preferito, o con un suffisso numerico se
  /// quel prefisso è già legato a un altro namespace, e restituisce il prefisso usato.
  private static func declare(_ namespace: String, on element: XMLElement) -> String {
    let base = XMPNamespace.preferredPrefix(for: namespace)
    var prefix = base
    var counter = 1
    while element.resolveNamespace(forName: "\(prefix):x") != nil {
      counter += 1
      prefix = "\(base)\(counter)"
    }
    let declaration = XMLNode.namespace(withName: prefix, stringValue: namespace) as! XMLNode
    element.addNamespace(declaration)
    return prefix
  }

  /// Il testo fra l'ultimo nodo prima di `<?xpacket end` e l'istruzione stessa: per un pacchetto
  /// XMP è il riempimento fra `</x:xmpmeta>` e `<?xpacket end`. Fuori dall'elemento radice l'XML
  /// ammette solo spazi, quindi l'ultimo `>` che precede l'istruzione chiude il nodo precedente.
  static func padding(in text: String) -> String? {
    guard let end = text.range(of: "<?xpacket end", options: .backwards),
      let close = text.range(of: ">", options: .backwards, range: text.startIndex..<end.lowerBound)
    else { return nil }
    return String(text[close.upperBound..<end.lowerBound])
  }

  /// Copia il documento se un altro pacchetto lo condivide, prima di modificarlo.
  private mutating func makeUnique() {
    if !isKnownUniquelyReferenced(&storage) {
      storage = Storage(storage.document.copy() as! XMLDocument)
    }
  }
}
