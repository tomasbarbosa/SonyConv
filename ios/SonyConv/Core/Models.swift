import Foundation

/// Tipo de ficheiro exposto pela câmara.
public enum MediaKind: String, Codable, Hashable, Sendable {
    case photo
    case video
}

/// Um elemento `<res>` do DIDL-Lite: um URL para uma versão do ficheiro.
/// A câmara expõe várias versões da mesma foto (miniatura, 2M, original...).
public struct DIDLResource: Hashable, Sendable {
    public var url: URL
    public var protocolInfo: String
    public var size: Int64?
    public var width: Int?
    public var height: Int?

    public init(url: URL, protocolInfo: String, size: Int64? = nil, width: Int? = nil, height: Int? = nil) {
        self.url = url
        self.protocolInfo = protocolInfo
        self.size = size
        self.width = width
        self.height = height
    }

    /// Ex.: "http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_LRG;DLNA.ORG_CI=0" -> "image/jpeg"
    public var mimeType: String {
        let parts = protocolInfo.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count >= 3 else { return "" }
        return parts[2].trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Quarto campo do protocolInfo (parâmetros DLNA).
    private var dlnaParameters: [String: String] {
        let parts = protocolInfo.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
        guard parts.count == 4 else { return [:] }
        var result: [String: String] = [:]
        for pair in parts[3].split(separator: ";") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2 {
                result[kv[0].trimmingCharacters(in: .whitespaces).uppercased()] =
                    kv[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return result
    }

    /// Perfil DLNA, ex.: JPEG_TN, JPEG_SM, JPEG_MED, JPEG_LRG.
    public var dlnaProfile: String? { dlnaParameters["DLNA.ORG_PN"]?.uppercased() }

    /// DLNA.ORG_CI: 0 = ficheiro original, 1 = versão convertida/redimensionada.
    public var isConverted: Bool? {
        switch dlnaParameters["DLNA.ORG_CI"] {
        case "0": return false
        case "1": return true
        default: return nil
        }
    }

    public var pixelCount: Int? {
        guard let w = width, let h = height else { return nil }
        return w * h
    }
}

/// Um objeto (pasta ou ficheiro) devolvido pelo ContentDirectory.
public struct DIDLObject: Hashable, Sendable {
    public var id: String
    public var parentID: String
    public var isContainer: Bool
    public var title: String
    public var upnpClass: String
    public var date: String?
    public var albumArtURL: URL?
    public var resources: [DIDLResource]

    public init(id: String, parentID: String, isContainer: Bool, title: String, upnpClass: String,
                date: String? = nil, albumArtURL: URL? = nil, resources: [DIDLResource] = []) {
        self.id = id
        self.parentID = parentID
        self.isContainer = isContainer
        self.title = title
        self.upnpClass = upnpClass
        self.date = date
        self.albumArtURL = albumArtURL
        self.resources = resources
    }
}

/// Uma foto ou vídeo pronto a importar.
public struct CameraMedia: Identifiable, Hashable, Sendable {
    public var id: String
    public var filename: String
    public var kind: MediaKind
    public var date: String?
    /// Versão original (sem conversão nem redimensionamento).
    public var original: DIDLResource
    public var thumbnailURL: URL?
    /// Versão média (ex.: JPEG_LRG 1616×1080) usada só na pré-visualização; nil = usar a miniatura.
    public var previewURL: URL?

    public init(id: String, filename: String, kind: MediaKind, date: String?, original: DIDLResource,
                thumbnailURL: URL?, previewURL: URL? = nil) {
        self.id = id
        self.filename = filename
        self.kind = kind
        self.date = date
        self.original = original
        self.thumbnailURL = thumbnailURL
        self.previewURL = previewURL
    }

    /// Chave estável usada para lembrar o que já foi importado.
    public var historyKey: String {
        "\(filename)|\(original.size.map(String.init) ?? "?")|\(date ?? "")"
    }
}

public enum CameraError: LocalizedError, Equatable {
    case invalidAddress(String)
    case cameraUnreachable(String)
    case badHTTPStatus(Int, String)
    case noContentDirectory
    case invalidResponse(String)
    case soapFault(String)
    case incompleteDownload(expected: Int64, received: Int64)
    case corruptFile(String)

    public var errorDescription: String? {
        switch self {
        case .invalidAddress(let a):
            return "Endereço da câmara inválido: \(a)"
        case .cameraUnreachable(let detail):
            return "Não foi possível contactar a câmara. Confirma que o iPhone está ligado ao Wi-Fi \"DIRECT-…\" da câmara e que a câmara está em \"Enviar p/ Smartphone\". (\(detail))"
        case .badHTTPStatus(let code, let url):
            return "A câmara respondeu com erro HTTP \(code) (\(url))."
        case .noContentDirectory:
            return "A câmara não anunciou o serviço de conteúdos (ContentDirectory)."
        case .invalidResponse(let detail):
            return "Resposta inesperada da câmara: \(detail)"
        case .soapFault(let detail):
            return "A câmara recusou o pedido: \(detail)"
        case .incompleteDownload(let expected, let received):
            return "Transferência incompleta (\(received) de \(expected) bytes)."
        case .corruptFile(let name):
            return "O ficheiro \(name) recebido não é válido."
        }
    }
}
