import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Árvore XML mínima (nomes sem prefixo de namespace), suficiente para UPnP/DIDL-Lite.
public final class XNode {
    public let name: String
    public let attributes: [String: String]
    public fileprivate(set) var children: [XNode] = []
    public fileprivate(set) var text: String = ""

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    public func child(_ name: String) -> XNode? {
        children.first { $0.name == name }
    }

    public func all(_ name: String) -> [XNode] {
        children.filter { $0.name == name }
    }

    /// Procura em profundidade todos os descendentes com este nome.
    public func descendants(_ name: String) -> [XNode] {
        var result: [XNode] = []
        for c in children {
            if c.name == name { result.append(c) }
            result.append(contentsOf: c.descendants(name))
        }
        return result
    }

    public func firstDescendant(_ name: String) -> XNode? {
        for c in children {
            if c.name == name { return c }
            if let found = c.firstDescendant(name) { return found }
        }
        return nil
    }

    public var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Atributo pelo nome local (ignora prefixos como "dlna:").
    public func attribute(_ localName: String) -> String? {
        if let v = attributes[localName] { return v }
        for (k, v) in attributes where XNode.localName(k) == localName { return v }
        return nil
    }

    static func localName(_ qualified: String) -> String {
        if let idx = qualified.lastIndex(of: ":") {
            return String(qualified[qualified.index(after: idx)...])
        }
        return qualified
    }

    public static func parse(_ data: Data) throws -> XNode {
        let builder = XMLTreeBuilder()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = builder
        let ok = parser.parse()
        guard ok, let root = builder.root else {
            let detail = parser.parserError?.localizedDescription ?? "XML inválido"
            throw CameraError.invalidResponse(detail)
        }
        return root
    }

    public static func parse(_ string: String) throws -> XNode {
        try parse(Data(string.utf8))
    }
}

private final class XMLTreeBuilder: NSObject, XMLParserDelegate {
    var root: XNode?
    private var stack: [XNode] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let node = XNode(name: XNode.localName(elementName), attributes: attributeDict)
        if let parent = stack.last {
            parent.children.append(node)
        } else {
            root = node
        }
        stack.append(node)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        _ = stack.popLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let s = String(data: CDATABlock, encoding: .utf8) {
            stack.last?.text += s
        }
    }
}

enum XMLEscape {
    static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default: out.append(ch)
            }
        }
        return out
    }
}
