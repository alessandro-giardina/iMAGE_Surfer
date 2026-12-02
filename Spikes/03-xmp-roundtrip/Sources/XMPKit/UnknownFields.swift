import Foundation

// Inventario dei campi sconosciuti di un sidecar (AC-8).
//
// Un campo sconosciuto è ciò che il banco non possiede e deve quindi conservare quando riscrive il
// rating. Un campo è «sopravvissuto invariato» quando il suo valore nell'inventario coincide.
//
// Il valore di un elemento è la sua forma canonica, `canonicalXMLStringPreservingComments(true)`,
// che porta con sé tutte le dichiarazioni di namespace in vista. Da quella forma si tolgono le
// sole dichiarazioni dei namespace posseduti dal banco e dallo scrittore simulato
// (`XMPNamespace.owned`): quando uno dei due aggiunge il proprio campo, la dichiarazione entra in
// vista di ogni elemento fratello, ma l'elemento non è cambiato.

/// L'inventario dei campi sconosciuti di un sidecar.
public enum UnknownFields {
  /// Chiave dell'attributo `x:xmptk` dell'elemento radice.
  public static let xmptkKey = "x:xmptk"
  /// Prefisso delle chiavi dei commenti, numerati da 1 in ordine di documento.
  public static let commentKeyPrefix = "commento#"
  /// Chiave dell'istruzione `<?xpacket begin?>`.
  public static let xpacketBeginKey = "xpacket-inizio"
  /// Chiave dell'istruzione `<?xpacket end?>`.
  public static let xpacketEndKey = "xpacket-fine"
  /// Chiave del riempimento: la sua lunghezza in caratteri, oppure `assente`.
  public static let paddingKey = "riempimento"
  /// Chiave della dichiarazione XML: `presente` o `assente`.
  public static let declarationKey = "dichiarazione-xml"

  /// L'inventario di un sidecar, per chiave:
  ///
  /// - `x:xmptk`, con il valore dell'attributo;
  /// - `commento#<n>` per ogni commento, con *n* da 1 in ordine di documento;
  /// - `<prefisso>:<nome>` per ogni attributo ed elemento figlio dei `rdf:Description`, con
  ///   l'indice del Description quando non è il primo (es. `altro:Valore@2`). Restano esclusi
  ///   `rdf:about`, le dichiarazioni di namespace, `xmp:Rating`, `xmp:Label`, `imgsurfer:*` e
  ///   `simw:*`. Un attributo vale il suo valore, un elemento la sua forma canonica;
  /// - `xpacket-inizio` e `xpacket-fine`, con la forma canonica dell'istruzione;
  /// - `riempimento`, con la lunghezza in caratteri del riempimento;
  /// - `dichiarazione-xml`, `presente` o `assente`.
  ///
  /// - Throws: `XMPParseError` se il sidecar non si analizza.
  public static func inventory(_ data: Data) throws(XMPParseError) -> [String: String] {
    let packet = try XMPPacket(data: data)
    let document = packet.document
    var fields: [String: String] = [:]

    func insert(_ key: String, _ value: String) {
      var unique = key
      var counter = 1
      while fields[unique] != nil {
        counter += 1
        unique = "\(key)~\(counter)"
      }
      fields[unique] = value
    }

    if let root = document.rootElement(),
      let xmptk = root.attribute(forLocalName: "xmptk", uri: XMPNamespace.x)
    {
      insert(xmptkKey, xmptk.stringValue ?? "")
    }

    for (index, comment) in comments(in: document).enumerated() {
      insert("\(commentKeyPrefix)\(index + 1)", canonical(comment))
    }

    for (index, description) in packet.descriptionElements.enumerated() {
      let suffix = index == 0 ? "" : "@\(index + 1)"
      for attribute in description.attributes ?? [] where !isOwned(attribute) {
        insert((attribute.name ?? "") + suffix, attribute.stringValue ?? "")
      }
      for case let element as XMLElement in description.children ?? [] where !isOwned(element) {
        insert((element.name ?? "") + suffix, canonical(element))
      }
    }

    for instruction in document.children ?? []
    where instruction.kind == .processingInstruction && instruction.name == "xpacket" {
      let content = instruction.stringValue ?? ""
      if content.hasPrefix("begin") {
        insert(xpacketBeginKey, canonical(instruction))
      } else if content.hasPrefix("end") {
        insert(xpacketEndKey, canonical(instruction))
      }
    }

    insert(paddingKey, packet.padding.map { String($0.count) } ?? "assente")
    insert(declarationKey, packet.hasXMLDeclaration ? "presente" : "assente")
    return fields
  }

  /// Vero per i nodi che il banco possiede o che non sono campi: `rdf:about`, `xmp:Rating`,
  /// `xmp:Label` e ogni nodo nei namespace di `XMPNamespace.owned`.
  static func isOwned(_ node: XMLNode) -> Bool {
    let uri = node.uri ?? ""
    let name = node.localName ?? ""
    if XMPNamespace.owned.contains(uri) { return true }
    if uri == XMPNamespace.rdf, name == "about" { return true }
    if uri == XMPNamespace.xmp, name == Judgment.ratingProperty || name == Judgment.labelProperty {
      return true
    }
    return false
  }

  /// I commenti del documento, in ordine di documento, anche fuori dall'elemento radice.
  static func comments(in document: XMLDocument) -> [XMLNode] {
    var found: [XMLNode] = []
    var stack: [XMLNode] = (document.children ?? []).reversed()
    while let node = stack.popLast() {
      if node.kind == .comment { found.append(node) }
      stack.append(contentsOf: (node.children ?? []).reversed())
    }
    return found
  }

  /// La forma canonica di `node`, senza le dichiarazioni dei namespace di `XMPNamespace.owned`.
  static func canonical(_ node: XMLNode) -> String {
    var text = node.canonicalXMLStringPreservingComments(true)
    for namespace in XMPNamespace.owned {
      let declaration = " xmlns:[^\\s=]+=\"\(NSRegularExpression.escapedPattern(for: namespace))\""
      text = text.replacingOccurrences(of: declaration, with: "", options: .regularExpression)
    }
    return text
  }
}
