import Foundation
import SwiftUI
import UIKit

enum AppTab: String, Hashable {
    case camera, transfers, settings
}

@MainActor
final class CameraViewModel: ObservableObject {
    enum Phase: Equatable {
        case idle, connecting, ready, importing
    }

    enum ItemState: Equatable {
        case queued
        case downloading
        case saved
        case failed(String)
    }

    private enum Keys {
        static let address = "sonyconv.cameraAddress"
        static let design = "sonyconv.design"
        static let showLock = "sonyconv.showLockOnLaunch"
        static let ssid = "sonyconv.cameraSSID"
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

    /// Texto do passo atual da ligação ("A ligar ao Wi-Fi…", "A ler as fotos…").
    @Published private(set) var connectStatus: String?
    /// true quando o iOS não deixou a app ligar-se sozinha e o utilizador tem de escolher a rede.
    @Published private(set) var needsManualWiFi = false
    /// Porque é que a câmara ainda não respondeu (mostrado enquanto a app espera).
    @Published private(set) var waitingHint: String?
    private var diagnoseNowRequested = false

    @Published var address: String {
        didSet { UserDefaults.standard.set(address, forKey: Keys.address) }
    }

    /// Separador visível (Câmara / Transferências / Definições).
    @Published var tab: AppTab = .camera

    /// Design escolhido em Definições.
    @Published var design: AppDesign {
        didSet { UserDefaults.standard.set(design.rawValue, forKey: Keys.design) }
    }

    /// Mostrar o ecrã AlbumBG (deslizar para cima) ao abrir a app.
    @Published var showLockOnLaunch: Bool {
        didSet { UserDefaults.standard.set(showLockOnLaunch, forKey: Keys.showLock) }
    }

    /// Ficheiros enviados para transferência nesta sessão (por ordem), para o separador Transferências.
    @Published private(set) var transferItems: [CameraMedia] = []
    @Published private(set) var currentTransferName: String?

    /// Modo demonstração: fotos de exemplo, sem câmara (para ver os designs).
    @Published private(set) var isDemo = false

    /// Nome da rede Wi-Fi da câmara (ex.: DIRECT-AbCd:ILCE-6000).
    @Published var wifiSSID: String {
        didSet { UserDefaults.standard.set(wifiSSID, forKey: Keys.ssid) }
    }

    /// Palavra-passe do Wi-Fi da câmara (guardada no Keychain).
    @Published var wifiPassword: String {
        didSet { KeychainStore.setPassword(wifiPassword) }
    }

    private let history = ImportHistory()
    private var client: CameraClient?
    private var importTask: Task<Void, Never>?
    private var connectTask: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        address = defaults.string(forKey: Keys.address) ?? CameraClient.defaultDescriptionURL
        design = defaults.string(forKey: Keys.design).flatMap(AppDesign.init(rawValue:)) ?? .estudio
        showLockOnLaunch = defaults.object(forKey: Keys.showLock) as? Bool ?? true
        wifiSSID = defaults.string(forKey: Keys.ssid) ?? ""
        wifiPassword = KeychainStore.password()
        importedCount = history.count
    }

    var trimmedSSID: String { wifiSSID.trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: - Ligação

    /// Botão "Ligar à câmara": liga ao Wi-Fi, espera pela câmara e lê as fotos, tudo sozinho.
    func startConnect() {
        guard connectTask == nil, phase != .connecting, phase != .importing else { return }
        connectTask = Task { [weak self] in
            await self?.connect()
            self?.connectTask = nil
        }
    }

    func cancelConnect() {
        connectTask?.cancel()
    }

    func connect() async {
        guard phase != .connecting, phase != .importing else { return }
        phase = .connecting
        lastSummary = nil
        needsManualWiFi = false
        waitingHint = nil
        diagnoseNowRequested = false
        defer {
            connectStatus = nil
            needsManualWiFi = false
            waitingHint = nil
        }
        do {
            let configured = try CameraClient(address: address).descriptionURL
            let locator = CameraLocator(configuredURL: configured)

            connectStatus = "A procurar a câmara…"
            var result = await locateWithRetries(locator)
            if case .notFound(let diagnosis) = result {
                if Self.isOnCameraNetwork(diagnosis) || trimmedSSID.isEmpty {
                    // Já está na rede da câmara (ou não há rede configurada): não adianta esperar.
                    throw ConnectError(diagnosis.message)
                }
                result = try await joinWiFiAndLocate(locator)
            }

            let url = try Self.resolve(result)
            if url != configured { address = url.absoluteString }
            let client = CameraClient(descriptionURL: url)

            connectStatus = "A ler as fotos da câmara…"
            let endpoint = try await client.discover()
            let items = try await client.listMedia(endpoint)
            self.client = client
            cameraName = endpoint.friendlyName
            media = items
            states = [:]
            selection = []
            isDemo = false
            phase = .ready
            if items.isEmpty {
                errorMessage = "A câmara não tem fotos disponíveis. No menu da câmara escolhe \"Enviar p/ Smartphone\" → \"Selec. no Smartphone\"."
            }
        } catch {
            phase = media.isEmpty ? .idle : .ready
            if !(error is CancellationError) {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Botão "Já estou ligado": pára de esperar e mostra o motivo exato de a câmara não responder.
    func diagnoseNow() {
        diagnoseNowRequested = true
    }

    private struct ConnectError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private static func isOnCameraNetwork(_ diagnosis: Diagnosis) -> Bool {
        diagnosis.interfaces.contains { $0.address.hasPrefix("192.168.122.") }
    }

    private static func resolve(_ result: LocateResult) throws -> URL {
        switch result {
        case .found(let url):
            return url
        case .remoteControlMode:
            throw ConnectError("A câmara está no modo \"Controlar c/ Smartphone\", que não dá acesso às fotos. Na câmara escolhe MENU → Sem fios → \"Enviar p/ Smartphone\" → \"Selec. no Smartphone\" e tenta de novo.")
        case .notFound(let diagnosis):
            throw ConnectError(diagnosis.message)
        }
    }

    /// Procura a câmara; se o iPhone já estiver na rede dela, tenta mais algumas vezes
    /// (na 1.ª utilização o iOS mostra o pedido de "Rede local" e os primeiros pedidos falham).
    private func locateWithRetries(_ locator: CameraLocator) async -> LocateResult {
        var result = await locator.locate()
        var attempt = 1
        while case .notFound(let d) = result, Self.isOnCameraNetwork(d), attempt < 4, !Task.isCancelled {
            connectStatus = "A câmara ainda não respondeu. Se o iOS pedir acesso à rede local, carrega em \"Permitir\"…"
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            result = await locator.locate()
            attempt += 1
        }
        return result
    }

    /// Liga o iPhone ao Wi-Fi da câmara e espera que ela responda. Se o iOS não deixar a app
    /// ligar-se sozinha, copia a palavra-passe e espera que o utilizador se ligue nas Definições.
    private func joinWiFiAndLocate(_ locator: CameraLocator) async throws -> LocateResult {
        let ssid = trimmedSSID
        connectStatus = "A ligar ao Wi-Fi \(ssid)…"
        switch await WiFiJoiner.join(ssid: ssid, password: wifiPassword) {
        case .joined, .alreadyConnected:
            connectStatus = "À espera da câmara…"
            return try await waitForCamera(locator, seconds: 30)
        case .denied:
            throw ConnectError("Ligação ao Wi-Fi cancelada. Carrega em \"Ligar à câmara\" e escolhe \"Ligar\" no aviso do iOS.")
        case .invalidPassword:
            throw ConnectError("A palavra-passe do Wi-Fi não é válida (deve ter pelo menos 8 caracteres). Confirma-a no ecrã da câmara.")
        case .unavailable:
            if !wifiPassword.isEmpty { UIPasteboard.general.string = wifiPassword }
            needsManualWiFi = true
            connectStatus = "À espera que te ligues à rede \(ssid)…"
            defer { needsManualWiFi = false }
            return try await waitForCamera(locator, seconds: 300)
        }
    }

    /// Repete a procura até a câmara aparecer, o tempo acabar, o utilizador carregar em
    /// "Já estou ligado", ou o iPhone estar na rede da câmara e ela continuar sem responder.
    private func waitForCamera(_ locator: CameraLocator, seconds: TimeInterval) async throws -> LocateResult {
        let deadline = Date().addingTimeInterval(seconds)
        var failuresOnCameraNetwork = 0
        while true {
            try Task.checkCancellation()
            let result = await locator.locate()
            guard case .notFound(let diagnosis) = result else { return result }
            if Self.isOnCameraNetwork(diagnosis) {
                failuresOnCameraNetwork += 1
                waitingHint = "O iPhone já está na rede da câmara, mas ela ainda não respondeu. Se o iOS pedir acesso à rede local, carrega em \"Permitir\"."
            } else if let wifi = diagnosis.interfaces.first(where: { $0.name == "en0" }) {
                waitingHint = "Ainda não estás na rede da câmara (IP do iPhone: \(wifi.address))."
            } else {
                waitingHint = "Ainda não estás ligado a nenhum Wi-Fi."
            }
            if diagnoseNowRequested || failuresOnCameraNetwork >= 4 || Date() >= deadline {
                diagnoseNowRequested = false
                return result
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    /// Abre as Definições do Wi-Fi (ou, se o iOS não deixar, as Definições).
    func openWiFiSettings() {
        Task {
            if let wifi = URL(string: "App-Prefs:WIFI"), await UIApplication.shared.open(wifi) { return }
            if let settings = URL(string: UIApplication.openSettingsURLString) {
                _ = await UIApplication.shared.open(settings)
            }
        }
    }

    func disconnect() {
        guard phase != .importing else { return }
        isDemo = false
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
        guard phase == .ready else { return }
        let items = media.filter { selection.contains($0.id) }
        guard !items.isEmpty else { return }
        enqueue(items)
        tab = .transfers
        if isDemo {
            importTask = Task { [weak self] in await self?.runDemoImport(items) }
        } else if let client {
            importTask = Task { [weak self] in await self?.runImport(items, client: client) }
        }
    }

    /// Volta a tentar os ficheiros que falharam.
    func retryFailed() {
        let failedIDs = transferItems.filter { if case .failed? = states[$0.id] { return true } else { return false } }.map(\.id)
        guard !failedIDs.isEmpty else { return }
        selection = Set(failedIDs)
        startImport()
    }

    var failedCount: Int {
        transferItems.filter { if case .failed? = states[$0.id] { return true } else { return false } }.count
    }

    func clearFinishedTransfers() {
        guard phase != .importing else { return }
        transferItems.removeAll { item in
            switch states[item.id] {
            case .saved?, .failed?, nil: return true
            default: return false
            }
        }
    }

    private func enqueue(_ items: [CameraMedia]) {
        for item in items {
            if !transferItems.contains(where: { $0.id == item.id }) { transferItems.append(item) }
            states[item.id] = .queued
        }
    }

    func cancelImport() {
        importTask?.cancel()
    }

    private func runImport(_ items: [CameraMedia], client: CameraClient) async {
        guard await PhotoLibrarySaver.requestAccess() else {
            for item in items where states[item.id] == .queued { states[item.id] = nil }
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
            currentTransferName = item.filename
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
        for item in items where states[item.id] == .queued { states[item.id] = nil }
        currentTransferName = nil
        UIApplication.shared.isIdleTimerDisabled = false
        importedCount = history.count
        importTask = nil
        phase = .ready

        var summary = "\(saved) \(saved == 1 ? "ficheiro guardado" : "ficheiros guardados") na Galeria"
        if failed > 0 { summary += " · \(failed) com erro" }
        if cancelled { summary += " · cancelado" }
        lastSummary = summary
    }

    // MARK: - Modo demonstração

    /// Mostra fotos de exemplo, para experimentar os designs sem a câmara.
    func startDemo() {
        guard phase != .importing else { return }
        media = DemoData.makeMedia()
        cameraName = "ILCE-6000 · demonstração"
        selection = []
        states = [:]
        transferItems = []
        lastSummary = nil
        isDemo = true
        client = nil
        phase = .ready
        tab = .camera
    }

    /// Estado de exemplo para capturas de ecrã (argumentos -demoSelect N e -demoTransfers YES).
    func applyDemoScenario(select: Int, transfers: Bool) {
        startDemo()
        selection = Set(media.prefix(select).map(\.id))
        guard transfers else { return }
        let items = Array(media.prefix(7))
        transferItems = items
        for (i, item) in items.enumerated() {
            switch i {
            case 0, 1, 2: states[item.id] = .saved
            case 3: states[item.id] = .downloading
            case 4: states[item.id] = .failed("A ligação à câmara foi interrompida.")
            default: states[item.id] = .queued
            }
        }
        currentTransferName = items[3].filename
        progressDone = 4
        progressTotal = items.count
        phase = .importing
    }

    private func runDemoImport(_ items: [CameraMedia]) async {
        phase = .importing
        progressDone = 0
        progressTotal = items.count
        lastSummary = nil
        var cancelled = false
        for item in items {
            if Task.isCancelled { cancelled = true; break }
            states[item.id] = .downloading
            currentTransferName = item.filename
            do {
                try await Task.sleep(nanoseconds: 700_000_000)
            } catch {
                states[item.id] = nil
                cancelled = true
                break
            }
            states[item.id] = .saved
            selection.remove(item.id)
            progressDone += 1
        }
        for item in items where states[item.id] == .queued { states[item.id] = nil }
        currentTransferName = nil
        importTask = nil
        phase = .ready
        lastSummary = "Demonstração: \(progressDone) ficheiros \"guardados\" (nada foi gravado na Galeria)" + (cancelled ? " · cancelado" : "")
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
