import Foundation

/// Lê os dados EXIF do original pedindo só o início do ficheiro à câmara.
@MainActor
final class PhotoInfoLoader: ObservableObject {
    @Published private(set) var info: PhotoInfo?
    @Published private(set) var isLoading = false

    private static var cache: [URL: PhotoInfo] = [:]

    func load(_ item: CameraMedia?, demo: Bool) async {
        info = nil
        isLoading = false
        guard let item, item.kind == .photo else { return }
        if demo {
            info = DemoData.photoInfo(for: item)
            return
        }
        let url = item.original.url
        if let cached = Self.cache[url] {
            info = cached
            return
        }
        isLoading = true
        do {
            // A deslizar depressa não vale a pena pedir os dados de todas as fotos.
            try await Task.sleep(nanoseconds: 250_000_000)
            let header = try await Self.header(of: url)
            try Task.checkCancellation()
            if let found = ExifReader.read(header), !found.isEmpty {
                Self.cache[url] = found
                info = found
            }
        } catch {
            if Task.isCancelled { return } // já há outra foto a carregar
        }
        isLoading = false
    }

    nonisolated private static func header(of url: URL) async throws -> Data {
        let limit = ExifReader.headerLength
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("bytes=0-\(limit - 1)", forHTTPHeaderField: "Range")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        var data = Data()
        data.reserveCapacity(limit)
        // Se a câmara ignorar o Range e mandar tudo, para-se aqui e a ligação é fechada.
        for try await byte in bytes {
            data.append(byte)
            if data.count >= limit { break }
        }
        bytes.task.cancel()
        return data
    }
}
