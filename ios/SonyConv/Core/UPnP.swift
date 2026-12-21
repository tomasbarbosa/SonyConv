import Foundation

/// Endereço do serviço ContentDirectory da câmara.
public struct ContentDirectoryEndpoint: Hashable, Sendable {
    public var controlURL: URL
    public var serviceType: String
    public var friendlyName: String?

    public init(controlURL: URL, serviceType: String, friendlyName: String?) {
        self.controlURL = controlURL
        self.serviceType = serviceType
        self.friendlyName = friendlyName
    }
}

public enum DeviceDescriptionParser {
    /// Lê o XML de descrição UPnP (ex.: DmsRmtDesc.xml) e encontra o ContentDirectory.
    public static func parse(_ data: Data, descriptionURL: URL) throws -> ContentDirectoryEndpoint {
        let root = try XNode.parse(data)

        var base = descriptionURL
        if let urlBase = root.child("URLBase")?.trimmedText, !urlBase.isEmpty, let u = URL(string: urlBase) {
            base = u
        }

        let friendlyName = root.firstDescendant("friendlyName")?.trimmedText
        for service in root.descendants("service") {
            let type = service.child("serviceType")?.trimmedText ?? ""
            guard type.contains(":service:ContentDirectory:") else { continue }
            guard let control = service.child("controlURL")?.trimmedText, !control.isEmpty,
                  let url = URL(string: control, relativeTo: base)?.absoluteURL else {
                throw CameraError.noContentDirectory
            }
            return ContentDirectoryEndpoint(controlURL: url, serviceType: type,
                                            friendlyName: (friendlyName?.isEmpty ?? true) ? nil : friendlyName)
        }
        throw CameraError.noContentDirectory
    }
}

/// Resultado de uma chamada Browse.
public struct BrowseResult: Sendable {
    public var objects: [DIDLObject]
    public var numberReturned: Int
    public var totalMatches: Int
}

public enum SOAP {
    public static func browseBody(serviceType: String, objectID: String, startingIndex: Int, requestedCount: Int) -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
        <s:Body>
        <u:Browse xmlns:u="\(XMLEscape.escape(serviceType))">
        <ObjectID>\(XMLEscape.escape(objectID))</ObjectID>
        <BrowseFlag>BrowseDirectChildren</BrowseFlag>
        <Filter>*</Filter>
        <StartingIndex>\(startingIndex)</StartingIndex>
        <RequestedCount>\(requestedCount)</RequestedCount>
        <SortCriteria></SortCriteria>
        </u:Browse>
        </s:Body>
        </s:Envelope>
        """
    }

    public static func parseBrowseResponse(_ data: Data, baseURL: URL) throws -> BrowseResult {
        let root = try XNode.parse(data)
        if let fault = root.firstDescendant("Fault") {
            let desc = fault.firstDescendant("errorDescription")?.trimmedText
                ?? fault.firstDescendant("faultstring")?.trimmedText
                ?? "erro desconhecido"
            throw CameraError.soapFault(desc)
        }
        guard let resultNode = root.firstDescendant("Result") else {
            throw CameraError.invalidResponse("falta o elemento Result")
        }
        let didl = resultNode.text
        let objects = didl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? [] : try DIDLParser.parse(didl, baseURL: baseURL)
        let returned = Int(root.firstDescendant("NumberReturned")?.trimmedText ?? "") ?? objects.count
        let total = Int(root.firstDescendant("TotalMatches")?.trimmedText ?? "") ?? returned
        return BrowseResult(objects: objects, numberReturned: returned, totalMatches: total)
    }
}

public enum DIDLParser {
    public static func parse(_ didl: String, baseURL: URL) throws -> [DIDLObject] {
        let root = try XNode.parse(didl)
        var result: [DIDLObject] = []
        for node in root.children where node.name == "container" || node.name == "item" {
            let isContainer = node.name == "container"
            var resources: [DIDLResource] = []
            for res in node.all("res") {
                let raw = res.trimmedText
                guard !raw.isEmpty, let url = URL(string: raw, relativeTo: baseURL)?.absoluteURL else { continue }
                var r = DIDLResource(url: url, protocolInfo: res.attribute("protocolInfo") ?? "")
                if let s = res.attribute("size"), let v = Int64(s.trimmingCharacters(in: .whitespaces)) { r.size = v }
                if let resolution = res.attribute("resolution") {
                    let parts = resolution.lowercased().split(separator: "x")
                    if parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]) {
                        r.width = w
                        r.height = h
                    }
                }
                resources.append(r)
            }
            var albumArt: URL?
            if let art = node.child("albumArtURI")?.trimmedText, !art.isEmpty {
                albumArt = URL(string: art, relativeTo: baseURL)?.absoluteURL
            }
            result.append(DIDLObject(
                id: node.attribute("id") ?? "",
                parentID: node.attribute("parentID") ?? "",
                isContainer: isContainer,
                title: node.child("title")?.trimmedText ?? "",
                upnpClass: node.child("class")?.trimmedText ?? "",
                date: node.child("date")?.trimmedText,
                albumArtURL: albumArt,
                resources: resources))
        }
        return result
    }
}

/// Escolhe, entre as várias versões que a câmara oferece, a original em resolução total.
public enum ResourceSelector {
    /// Ordem dos perfis DLNA JPEG (do mais pequeno ao maior). Sem perfil = desconhecido (tratado como grande).
    static func profileRank(_ r: DIDLResource) -> Int {
        guard let p = r.dlnaProfile else { return 3 }
        if p.hasSuffix("_TN") { return 0 }
        if p.hasSuffix("_SM") { return 1 }
        if p.hasSuffix("_MED") { return 2 }
        return 3
    }

    static func originalRank(_ r: DIDLResource) -> Int {
        switch r.isConverted {
        case .some(false): return 2   // DLNA.ORG_CI=0 -> ficheiro original
        case .none: return 1
        case .some(true): return 0    // versão convertida
        }
    }

    /// true se `a` for melhor candidato a "original" do que `b`.
    static func isBetter(_ a: DIDLResource, than b: DIDLResource) -> Bool {
        let oa = originalRank(a), ob = originalRank(b)
        if oa != ob { return oa > ob }
        if let sa = a.size, let sb = b.size, sa != sb { return sa > sb }
        if let pa = a.pixelCount, let pb = b.pixelCount, pa != pb { return pa > pb }
        let ra = profileRank(a), rb = profileRank(b)
        if ra != rb { return ra > rb }
        return false
    }

    public static func kind(of object: DIDLObject) -> MediaKind? {
        let cls = object.upnpClass.lowercased()
        if cls.hasPrefix("object.item.imageitem") { return .photo }
        if cls.hasPrefix("object.item.videoitem") { return .video }
        let mimes = object.resources.map(\.mimeType)
        if mimes.contains(where: { $0.hasPrefix("image/") }) { return .photo }
        if mimes.contains(where: { $0.hasPrefix("video/") }) { return .video }
        return nil
    }

    public static func original(in resources: [DIDLResource], kind: MediaKind) -> DIDLResource? {
        let prefix = kind == .photo ? "image/" : "video/"
        var candidates = resources.filter { $0.mimeType.hasPrefix(prefix) }
        if candidates.isEmpty { candidates = resources.filter { $0.mimeType.isEmpty } }
        guard var best = candidates.first else { return nil }
        for c in candidates.dropFirst() where isBetter(c, than: best) { best = c }
        return best
    }

    public static func thumbnail(for object: DIDLObject) -> URL? {
        if let art = object.albumArtURL { return art }
        let images = object.resources.filter { $0.mimeType.hasPrefix("image/") }
        if let tn = images.first(where: { $0.dlnaProfile?.hasSuffix("_TN") == true }) { return tn.url }
        if let sm = images.first(where: { $0.dlnaProfile?.hasSuffix("_SM") == true }) { return sm.url }
        guard var smallest = images.first else { return nil }
        for c in images.dropFirst() where isBetter(smallest, than: c) { smallest = c }
        return smallest.url
    }

    /// Versão para pré-visualizar: a maior imagem com até ~3 MP (a original de 24 MP é demasiado
    /// lenta pelo Wi-Fi da câmara). Se a câmara só tiver miniatura e original, usa a original.
    public static func preview(for object: DIDLObject, kind: MediaKind, original: DIDLResource) -> URL? {
        let limit = 3_200_000
        let images = object.resources.filter { $0.mimeType.hasPrefix("image/") && $0.url != original.url }
        func pixels(_ r: DIDLResource) -> Int {
            if let p = r.pixelCount { return p }
            switch profileRank(r) {
            case 0: return 160 * 120
            case 1: return 640 * 480
            case 2: return 1024 * 768
            default: return 1616 * 1080
            }
        }
        var best: DIDLResource?
        for r in images where pixels(r) <= limit && pixels(r) > 160 * 160 {
            if best.map({ pixels(r) > pixels($0) }) ?? true { best = r }
        }
        if let best { return best.url }
        return kind == .photo ? original.url : nil
    }

    public static func media(from object: DIDLObject) -> CameraMedia? {
        guard !object.isContainer, let kind = kind(of: object),
              let original = original(in: object.resources, kind: kind) else { return nil }
        return CameraMedia(id: object.id.isEmpty ? original.url.absoluteString : object.id,
                           filename: FileNames.filename(title: object.title, resource: original, kind: kind),
                           kind: kind,
                           date: object.date,
                           original: original,
                           thumbnailURL: thumbnail(for: object),
                           previewURL: preview(for: object, kind: kind, original: original))
    }
}

public enum FileNames {
    static func extensionFor(mime: String, kind: MediaKind) -> String {
        switch mime {
        case "image/jpeg", "image/jpg": return "JPG"
        case "image/heic", "image/heif": return "HEIC"
        case "image/png": return "PNG"
        case "image/x-sony-arw", "image/x-raw": return "ARW"
        case "video/mp4": return "MP4"
        case "video/quicktime": return "MOV"
        default: return kind == .photo ? "JPG" : "MP4"
        }
    }

    /// Nome de ficheiro seguro e com extensão (ex.: "DSC01234.JPG").
    public static func filename(title: String, resource: DIDLResource, kind: MediaKind) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>\u{0}")
        var name = title.components(separatedBy: forbidden).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || name == "." || name == ".." {
            name = resource.url.deletingPathExtension().lastPathComponent
        }
        if name.isEmpty || name == "/" { name = kind == .photo ? "foto" : "video" }
        if (name as NSString).pathExtension.isEmpty {
            let urlExt = resource.url.pathExtension
            name += "." + (urlExt.isEmpty ? extensionFor(mime: resource.mimeType, kind: kind) : urlExt)
        }
        return name
    }
}
