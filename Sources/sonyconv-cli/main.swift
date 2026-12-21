import Foundation
import SonyCore

// Uso: sonyconv-cli [endereço] [pasta-destino]
// Lista e transfere todos os originais da câmara para uma pasta (útil em Mac/Linux e para testes).
let args = CommandLine.arguments
let address = args.count > 1 ? args[1] : CameraClient.defaultDescriptionURL
let output = URL(fileURLWithPath: args.count > 2 ? args[2] : "SonyA6000", isDirectory: true)

func run() async -> Int32 {
    do {
        let client = try CameraClient(address: address)
        let endpoint = try await client.discover()
        print("Câmara: \(endpoint.friendlyName ?? "?") -> \(endpoint.controlURL)")
        let media = try await client.listMedia(endpoint)
        print("Encontrados \(media.count) ficheiros")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let staging = output.appendingPathComponent(".a-transferir", isDirectory: true)
        for (i, m) in media.enumerated() {
            let tmp = try await client.download(m, to: staging)
            let dest = output.appendingPathComponent(m.filename)
            if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
            try FileManager.default.moveItem(at: tmp, to: dest)
            try? FileManager.default.removeItem(at: tmp.deletingLastPathComponent())
            print("[\(i + 1)/\(media.count)] \(m.filename) (\(m.original.size.map { "\($0) bytes" } ?? "?"))")
        }
        try? FileManager.default.removeItem(at: staging)
        return 0
    } catch {
        FileHandle.standardError.write(Data("Erro: \(error.localizedDescription)\n".utf8))
        return 1
    }
}

let semaphore = DispatchSemaphore(value: 0)
var exitCode: Int32 = 0
Task {
    exitCode = await run()
    semaphore.signal()
}
semaphore.wait()
exit(exitCode)
