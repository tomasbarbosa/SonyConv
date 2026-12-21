import Foundation
import SwiftUI
import UIKit

@MainActor
final class CameraViewModel: ObservableObject {
    enum Phase: Equatable {
        case idle, connecting, ready, importing
    }

    enum ItemState: Equatable {
        case downloading
        case saved
        case failed(String)
    }

    private enum Keys {
        static let address = "sonyconv.cameraAddress"
        static let autoSelectNew = "sonyconv.autoSelectNew"
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var cameraName: String?
    @Published private(set) var media: [CameraMedia] = []
    @Published var selection: Set<String> = []
    @Published private(set) var states: [String: ItemState] = [:]
    @Published private(set) var progressDone = 0
    @Published private(set) var progressTotal = 0
    @Published private(set) var lastSummary: String?
    @Published private(set) var importedCount = 0
    @Published var errorMessage: String?

    @Published var address: String {
        didSet { UserDefaults.standard.set(address, forKey: Keys.address) }
    }

    @Published var autoSelectNew: Bool {
        didSet { UserDefaults.standard.set(autoSelectNew, forKey: Keys.autoSelectNew) }
    }

    private let history = ImportHistory()
    private var client: CameraClient?
    private var importTask: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        address = defaults.string(forKey: Keys.address) ?? CameraClient.defaultDescriptionURL
        autoSelectNew = defaults.object(forKey: Keys.autoSelectNew) as? Bool ?? true
        importedCount = history.count
    }

    // MARK: - Ligação

    func connect() async {
        guard phase != .connecting, phase != .importing else { return }
        phase = .connecting
        lastSummary = nil
        do {
            let client = try CameraClient(address: address)
            let endpoint: ContentDirectoryEndpoint
            do {
                endpoint = try await client.discover()
            } catch CameraError.cameraUnreachable(_) {
                // Na primeira utilização o iOS pede autorização de "Rede local" e o 1.º pedido falha.
                try await Task.sleep(nanoseconds: 2_000_000_000)
                endpoint = try await client.discover()
            }
            let items = try await client.listMedia(endpoint)
            self.client = client
            cameraName = endpoint.friendlyName
            media = items
            states = [:]
            selection = autoSelectNew ? Set(items.filter { !history.contains($0) }.map(\.id)) : []
            phase = .ready
            if items.isEmpty {
                errorMessage = "A câmara não tem fotos disponíveis. No menu da câmara escolhe \"Enviar p/ Smartphone\" → \"Selec. neste Smartphone\"."
            }
        } catch {
            phase = media.isEmpty ? .idle : .ready
            if !(error is CancellationError) {
                errorMessage = error.localizedDescription
            }
        }
    }

    func disconnect() {
        guard phase != .importing else { return }
        client = nil
        media = []
        selection = []
        states = [:]
        cameraName = nil
        lastSummary = nil
        phase = .idle
    }

    // MARK: - Seleção

    func isImported(_ item: CameraMedia) -> Bool {
        states[item.id] == .saved || history.contains(item)
    }

    func toggle(_ item: CameraMedia) {
        guard phase != .importing else { return }
        if selection.contains(item.id) {
            selection.remove(item.id)
        } else {
            selection.insert(item.id)
        }
    }

    func selectAll() { selection = Set(media.map(\.id)) }
    func selectNew() { selection = Set(media.filter { !isImported($0) }.map(\.id)) }
    func clearSelection() { selection = [] }

    func resetHistory() {
        history.reset()
        importedCount = 0
        objectWillChange.send()
    }

    // MARK: - Importação

    func startImport() {
        guard phase == .ready, let client else { return }
        let items = media.filter { selection.contains($0.id) }
        guard !items.isEmpty else { return }
        importTask = Task { [weak self] in
            await self?.runImport(items, client: client)
        }
    }

    func cancelImport() {
        importTask?.cancel()
    }

    private func runImport(_ items: [CameraMedia], client: CameraClient) async {
        guard await PhotoLibrarySaver.requestAccess() else {
            errorMessage = "Sem acesso à galeria. Ativa em Definições → Privacidade → Fotografias → SonyConv."
            return
        }

        phase = .importing
        progressDone = 0
        progressTotal = items.count
        lastSummary = nil
        UIApplication.shared.isIdleTimerDisabled = true

        let staging = FileManager.default.temporaryDirectory.appendingPathComponent("SonyConvImport", isDirectory: true)
        var saved = 0
        var failed = 0
        var cancelled = false

        for item in items {
            if Task.isCancelled { cancelled = true; break }
            states[item.id] = .downloading
            do {
                let file = try await downloadWithRetry(item, client: client, to: staging)
                defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
                try await PhotoLibrarySaver.save(fileURL: file, kind: item.kind, filename: item.filename)
                history.markImported(item)
                states[item.id] = .saved
                selection.remove(item.id)
                saved += 1
            } catch is CancellationError {
                states[item.id] = nil
                cancelled = true
                break
            } catch {
                states[item.id] = .failed(error.localizedDescription)
                failed += 1
            }
            progressDone += 1
        }

        try? FileManager.default.removeItem(at: staging)
        UIApplication.shared.isIdleTimerDisabled = false
        importedCount = history.count
        importTask = nil
        phase = .ready

        var summary = "\(saved) \(saved == 1 ? "ficheiro guardado" : "ficheiros guardados") na Galeria"
        if failed > 0 { summary += " · \(failed) com erro (continuam selecionados: carrega em Importar para tentar de novo)" }
        if cancelled { summary += " · cancelado" }
        lastSummary = summary
    }

    private func downloadWithRetry(_ item: CameraMedia, client: CameraClient, to dir: URL) async throws -> URL {
        do {
            return try await client.download(item, to: dir)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // O Wi-Fi da câmara às vezes falha um pedido; tenta mais uma vez.
            try await Task.sleep(nanoseconds: 1_000_000_000)
            return try await client.download(item, to: dir)
        }
    }
}
