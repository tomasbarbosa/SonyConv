import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum RemoteError: LocalizedError, Equatable {
    /// Erro devolvido pela câmara (código da Camera Remote API).
    case api(code: Int, message: String)
    case unsupported(String)
    case notReady

    /// A câmara ainda está a fotografar (exposição longa): é preciso esperar com awaitTakePicture.
    static let stillCapturing = 40403

    public var errorDescription: String? {
        switch self {
        case .api(let code, let message):
            if code == 40400 { return "A câmara não conseguiu disparar. Confirma a focagem e tenta de novo." }
            return "A câmara recusou o pedido (\(code): \(message))."
        case .unsupported(let method):
            return "Esta câmara não aceita o comando \(method) pelo Wi-Fi."
        case .notReady:
            return "A câmara não ficou pronta para fotografar. Confirma que está no modo de fotografia (não de vídeo) e tenta de novo."
        }
    }
}

/// Endereço do serviço de controlo remoto, lido da descrição UPnP.
public struct RemoteEndpoint: Equatable, Sendable {
    public var cameraURL: URL
    public var friendlyName: String?

    public init(cameraURL: URL, friendlyName: String?) {
        self.cameraURL = cameraURL
        self.friendlyName = friendlyName
    }

    public static func parse(_ data: Data) throws -> RemoteEndpoint {
        let root = try XNode.parse(data)
        for service in root.descendants("X_ScalarWebAPI_Service")
        where service.child("X_ScalarWebAPI_ServiceType")?.trimmedText == "camera" {
            guard let base = service.child("X_ScalarWebAPI_ActionList_URL")?.trimmedText,
                  let url = URL(string: base), url.host != nil else { continue }
            let name = root.firstDescendant("friendlyName")?.trimmedText
            return RemoteEndpoint(cameraURL: url.appendingPathComponent("camera"),
                                  friendlyName: (name?.isEmpty ?? true) ? nil : name)
        }
        throw CameraError.invalidResponse("a câmara não anunciou o controlo remoto")
    }
}

/// Cliente da Camera Remote API (JSON por HTTP), que a A6000 ativa no "Smart Remote".
/// As funções variam de câmara para câmara, por isso pergunta-se sempre quais estão disponíveis.
public final class RemoteCamera: @unchecked Sendable {
    public let endpoint: RemoteEndpoint
    private let session: URLSession

    public init(endpoint: RemoteEndpoint) {
        self.endpoint = endpoint
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        session = URLSession(configuration: config)
    }

    public static func connect(descriptionURL: URL) async throws -> RemoteCamera {
        var request = URLRequest(url: descriptionURL)
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await fetch(request, session: .shared)
        return RemoteCamera(endpoint: try RemoteEndpoint.parse(data))
    }

    // MARK: - JSON

    private static func fetch(_ request: URLRequest, session: URLSession) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw CameraError.invalidResponse("resposta não HTTP") }
            guard (200..<300).contains(http.statusCode) else {
                throw CameraError.badHTTPStatus(http.statusCode, request.url?.absoluteString ?? "")
            }
            return (data, http)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw CameraError.cameraUnreachable(error.localizedDescription)
        }
    }

    static func parseResult(_ data: Data) throws -> [Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CameraError.invalidResponse("JSON inválido")
        }
        if let error = object["error"] as? [Any], let code = (error.first as? NSNumber)?.intValue {
            throw RemoteError.api(code: code, message: error.dropFirst().first as? String ?? "erro")
        }
        guard let result = object["result"] as? [Any] else { throw CameraError.invalidResponse("sem resultado") }
        return result
    }

    private func call(_ method: String, _ params: [Any] = [], timeout: TimeInterval = 15) async throws -> [Any] {
        var request = URLRequest(url: endpoint.cameraURL)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "method": method, "params": params, "id": 1, "version": "1.0",
        ] as [String: Any])
        let (data, _) = try await Self.fetch(request, session: session)
        return try Self.parseResult(data)
    }

    // MARK: - Funções

    public func availableAPIs() async throws -> Set<String> {
        Set(try await call("getAvailableApiList").first as? [String] ?? [])
    }

    /// Põe a câmara pronta a fotografar e, se ela deixar, pede a foto original em vez da versão de 2 MP.
    public func prepare(readyTimeout: TimeInterval = 12) async throws {
        var apis = try await availableAPIs()
        if !apis.contains("actTakePicture"), apis.contains("startRecMode") {
            _ = try await call("startRecMode")
        }
        let deadline = Date().addingTimeInterval(readyTimeout)
        while !apis.contains("actTakePicture") {
            guard Date() < deadline else { throw RemoteError.notReady }
            try await Task.sleep(nanoseconds: 500_000_000)
            apis = try await availableAPIs()
        }
        if apis.contains("setPostviewImageSize") {
            // Se falhar, a câmara envia a versão reduzida; quem recebe confirma as dimensões reais.
            _ = try? await call("setPostviewImageSize", ["Original"])
        }
    }

    public func startLiveview() async throws -> URL {
        guard let text = try await call("startLiveview").first as? String, let url = URL(string: text) else {
            throw CameraError.invalidResponse("sem endereço da imagem ao vivo")
        }
        return url
    }

    /// Dispara uma vez e devolve o endereço da foto. Nunca repete o disparo sozinho,
    /// para não tirar duas fotos se a resposta se perder.
    public func takePicture() async throws -> URL {
        var result: [Any]
        do {
            result = try await call("actTakePicture", timeout: 60)
        } catch RemoteError.api(let code, _) where code == RemoteError.stillCapturing {
            result = try await awaitPicture()
        }
        guard let text = (result.first as? [String])?.first, let url = URL(string: text) else {
            throw CameraError.invalidResponse("a câmara não indicou a foto tirada")
        }
        return url
    }

    private func awaitPicture() async throws -> [Any] {
        for _ in 0..<20 {
            do {
                return try await call("awaitTakePicture", timeout: 60)
            } catch RemoteError.api(let code, _) where code == RemoteError.stillCapturing {
                try await Task.sleep(nanoseconds: 300_000_000)
            }
        }
        throw RemoteError.notReady
    }

    /// Transfere a foto acabada de tirar, byte a byte, com as mesmas verificações da importação.
    public func download(_ url: URL, to directory: URL) async throws -> URL {
        var name = url.lastPathComponent
        if !["jpg", "jpeg"].contains((name as NSString).pathExtension.lowercased()) { name += ".JPG" }
        let resource = DIDLResource(url: url, protocolInfo: "http-get:*:image/jpeg:*")
        let media = CameraMedia(id: url.absoluteString, filename: name, kind: .photo, date: nil,
                                original: resource, thumbnailURL: nil)
        return try await CameraClient(descriptionURL: url).download(media, to: directory)
    }

    public func shutdown() async {
        _ = try? await call("stopLiveview", timeout: 3)
        _ = try? await call("stopRecMode", timeout: 3)
    }

    /// A menor foto que a A6000 grava tem 3008 px de largura; a versão reduzida do Wi-Fi tem 1616.
    public static func isFullSize(_ info: PhotoInfo?) -> Bool {
        guard let w = info?.pixelWidth, let h = info?.pixelHeight else { return false }
        return max(w, h) >= 2400
    }
}

// MARK: - Imagem ao vivo

/// Separa os JPEG do fluxo contínuo da câmara. Cada pacote tem 8 bytes de cabeçalho comum,
/// 128 bytes de cabeçalho da imagem, o JPEG e enchimento.
public struct LiveviewParser {
    private var buffer: [UInt8] = []
    private static let headerSize = 136
    private static let startCode: [UInt8] = [0x24, 0x35, 0x68, 0x79]
    private static let maxPayload = 4 * 1024 * 1024

    public init() {}

    public mutating func feed(_ data: Data) -> [Data] {
        buffer.append(contentsOf: data)
        var frames: [Data] = []
        var pos = 0
        while buffer.count - pos >= Self.headerSize {
            let payload = Int(buffer[pos + 12]) << 16 | Int(buffer[pos + 13]) << 8 | Int(buffer[pos + 14])
            guard buffer[pos] == 0xFF, Array(buffer[(pos + 8)..<(pos + 12)]) == Self.startCode,
                  payload <= Self.maxPayload else {
                pos += 1 // dessincronizado: procura o pacote seguinte
                continue
            }
            let end = pos + Self.headerSize + payload + Int(buffer[pos + 15])
            guard buffer.count >= end else { break }
            if buffer[pos + 1] == 0x01, payload > 0 {
                frames.append(Data(buffer[(pos + Self.headerSize)..<(pos + Self.headerSize + payload)]))
            }
            pos = end
        }
        buffer.removeFirst(pos)
        return frames
    }
}

public enum LiveviewStream {
    /// Imagens JPEG ao vivo. Se a app não acompanhar, descarta as antigas e fica só com a mais recente.
    public static func frames(from url: URL, idleTimeout: TimeInterval = 10) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = idleTimeout
            config.urlCache = nil
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            let session = URLSession(configuration: config, delegate: Receiver(continuation), delegateQueue: queue)
            let task = session.dataTask(with: url)
            continuation.onTermination = { _ in
                task.cancel()
                session.invalidateAndCancel()
            }
            task.resume()
        }
    }

    private final class Receiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let continuation: AsyncThrowingStream<Data, Error>.Continuation
        private var parser = LiveviewParser() // só usado na fila (série) da sessão

        init(_ continuation: AsyncThrowingStream<Data, Error>.Continuation) {
            self.continuation = continuation
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            for frame in parser.feed(data) { continuation.yield(frame) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            continuation.finish(throwing: error)
        }
    }
}
