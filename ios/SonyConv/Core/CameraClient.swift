import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Cliente para o servidor de conteúdos (UPnP/DLNA) que a Sony A6000 ativa
/// no modo "Enviar p/ Smartphone".
public final class CameraClient: @unchecked Sendable {
    /// Endereço por omissão da A6000 (e da maioria das Sony) neste modo.
    public static let defaultDescriptionURL = "http://192.168.122.1:64321/DmsRmtDesc.xml"

    public let descriptionURL: URL
    private let session: URLSession
    private let pageSize = 50
    private let maxDepth = 10

    public init(descriptionURL: URL, session: URLSession? = nil) {
        self.descriptionURL = descriptionURL
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 60 * 30
            config.httpMaximumConnectionsPerHost = 2
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.urlCache = nil
            self.session = URLSession(configuration: config)
        }
    }

    public convenience init(address: String) throws {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil else {
            throw CameraError.invalidAddress(trimmed)
        }
        self.init(descriptionURL: url)
    }

    // MARK: - Pedidos HTTP

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw CameraError.cameraUnreachable(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw CameraError.invalidResponse("resposta não HTTP")
        }
        return (data, http)
    }

    // MARK: - Disponibilidade

    /// true se a câmara responder dentro de `timeout` segundos (sem lançar erros).
    public func probe(timeout: TimeInterval = 2) async -> Bool {
        var request = URLRequest(url: descriptionURL)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        guard let (_, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else { return false }
        return (200..<300).contains(http.statusCode)
    }

    /// Espera até a câmara responder (ex.: enquanto o iPhone se liga ao Wi-Fi dela).
    /// Devolve false se passar `seconds` sem resposta. Respeita o cancelamento da tarefa.
    public func waitUntilReachable(seconds: TimeInterval, interval: TimeInterval = 1.5) async throws -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            try Task.checkCancellation()
            if await probe(timeout: 2) { return true }
            try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
        }
        return await probe(timeout: 2)
    }

    // MARK: - Descoberta

    public func discover() async throws -> ContentDirectoryEndpoint {
        var request = URLRequest(url: descriptionURL)
        request.httpMethod = "GET"
        let (data, http) = try await perform(request)
        guard (200..<300).contains(http.statusCode) else {
            throw CameraError.badHTTPStatus(http.statusCode, descriptionURL.absoluteString)
        }
        return try DeviceDescriptionParser.parse(data, descriptionURL: descriptionURL)
    }

    // MARK: - Navegação

    public func browse(_ endpoint: ContentDirectoryEndpoint, objectID: String) async throws -> [DIDLObject] {
        var all: [DIDLObject] = []
        var start = 0
        while true {
            try Task.checkCancellation()
            var request = URLRequest(url: endpoint.controlURL)
            request.httpMethod = "POST"
            request.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
            request.setValue("\"\(endpoint.serviceType)#Browse\"", forHTTPHeaderField: "SOAPACTION")
            request.httpBody = Data(SOAP.browseBody(serviceType: endpoint.serviceType, objectID: objectID,
                                                    startingIndex: start, requestedCount: pageSize).utf8)
            let (data, http) = try await perform(request)
            // Erros SOAP chegam com HTTP 500 e um corpo <Fault>.
            if !(200..<300).contains(http.statusCode) {
                do {
                    _ = try SOAP.parseBrowseResponse(data, baseURL: endpoint.controlURL)
                } catch let error as CameraError {
                    if case .soapFault = error { throw error }
                } catch {}
                throw CameraError.badHTTPStatus(http.statusCode, endpoint.controlURL.absoluteString)
            }
            let page = try SOAP.parseBrowseResponse(data, baseURL: endpoint.controlURL)
            all.append(contentsOf: page.objects)
            let received = max(page.numberReturned, page.objects.count)
            start += received
            if received == 0 || start >= page.totalMatches { break }
        }
        return all
    }

    /// Percorre todas as pastas da câmara e devolve fotos/vídeos (sem duplicados).
    public func listMedia(_ endpoint: ContentDirectoryEndpoint) async throws -> [CameraMedia] {
        var queue: [(id: String, depth: Int)] = [("0", 0)]
        var visited: Set<String> = []
        var seenURLs: Set<URL> = []
        var media: [CameraMedia] = []

        while !queue.isEmpty {
            let (id, depth) = queue.removeFirst()
            guard visited.insert(id).inserted else { continue }
            let objects = try await browse(endpoint, objectID: id)
            for object in objects {
                if object.isContainer {
                    if depth < maxDepth, !object.id.isEmpty { queue.append((object.id, depth + 1)) }
                } else if let m = ResourceSelector.media(from: object), seenURLs.insert(m.original.url).inserted {
                    media.append(m)
                }
            }
        }
        // Mais recentes primeiro (datas ISO 8601 ordenam-se como texto); depois pelo nome.
        return media.sorted { a, b in
            let da = a.date ?? "", db = b.date ?? ""
            if da != db { return da > db }
            return a.filename.localizedStandardCompare(b.filename) == .orderedDescending
        }
    }

    // MARK: - Transferência

    /// Transfere o ficheiro original, byte a byte, para `directory`.
    /// Não há qualquer conversão nem redimensionamento: os bytes são gravados tal como a câmara os envia.
    public func download(_ media: CameraMedia, to directory: URL) async throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent(media.filename)
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)

        var request = URLRequest(url: media.original.url)
        request.httpMethod = "GET"
        request.timeoutInterval = 120

        #if canImport(FoundationNetworking)
        // Linux (testes/CLI): a API assíncrona de download não está disponível.
        let (data, http) = try await perform(request)
        guard (200..<300).contains(http.statusCode) else {
            throw CameraError.badHTTPStatus(http.statusCode, media.original.url.absoluteString)
        }
        try data.write(to: destination, options: .atomic)
        #else
        let tempURL: URL
        let response: URLResponse
        do {
            (tempURL, response) = try await session.download(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw CameraError.cameraUnreachable(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw CameraError.invalidResponse("resposta não HTTP")
        }
        guard (200..<300).contains(http.statusCode) else {
            try? fm.removeItem(at: tempURL)
            throw CameraError.badHTTPStatus(http.statusCode, media.original.url.absoluteString)
        }
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.moveItem(at: tempURL, to: destination)
        #endif

        do {
            try Self.verify(fileAt: destination, media: media, response: http)
        } catch {
            try? fm.removeItem(at: destination.deletingLastPathComponent())
            throw error
        }
        return destination
    }

    /// Confirma que o ficheiro chegou inteiro e é válido.
    static func verify(fileAt url: URL, media: CameraMedia, response: HTTPURLResponse) throws {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let received = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        if let expected = media.original.size, expected > 0, expected != received {
            throw CameraError.incompleteDownload(expected: expected, received: received)
        }
        let encoding = response.value(forHTTPHeaderField: "Content-Encoding")?.lowercased() ?? "identity"
        if encoding == "identity",
           let lengthHeader = response.value(forHTTPHeaderField: "Content-Length"),
           let expected = Int64(lengthHeader), expected > 0, expected != received {
            throw CameraError.incompleteDownload(expected: expected, received: received)
        }
        guard received > 0 else { throw CameraError.corruptFile(media.filename) }

        if media.original.mimeType == "image/jpeg" || media.original.mimeType == "image/jpg" {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let head = handle.readData(ofLength: 2)
            guard head.count == 2, head[head.startIndex] == 0xFF, head[head.startIndex + 1] == 0xD8 else {
                throw CameraError.corruptFile(media.filename)
            }
        }
    }
}
