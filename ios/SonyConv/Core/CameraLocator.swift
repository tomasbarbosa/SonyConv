import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Interface de rede IPv4 do aparelho (ex.: en0 = Wi-Fi no iPhone).
public struct NetworkInterfaceInfo: Equatable, Sendable {
    public var name: String
    public var address: String
    public var netmask: String

    /// Primeiro endereço da sub-rede (normalmente o router / a câmara: x.x.x.1).
    public var gatewayGuess: String? {
        guard let a = NetworkInterfaceInfo.parse(address), let m = NetworkInterfaceInfo.parse(netmask) else { return nil }
        let network = a & m
        let candidate = network | 1
        guard candidate != a else { return nil }
        return NetworkInterfaceInfo.format(candidate)
    }

    static func parse(_ s: String) -> UInt32? {
        let parts = s.split(separator: ".").compactMap { UInt32($0) }
        guard parts.count == 4, parts.allSatisfy({ $0 < 256 }) else { return nil }
        return parts[0] << 24 | parts[1] << 16 | parts[2] << 8 | parts[3]
    }

    static func format(_ v: UInt32) -> String {
        "\(v >> 24 & 255).\(v >> 16 & 255).\(v >> 8 & 255).\(v & 255)"
    }

    /// Interfaces IPv4 ativas, excluindo a de loopback.
    public static func current() -> [NetworkInterfaceInfo] {
        var result: [NetworkInterfaceInfo] = []
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ifa = cursor {
            defer { cursor = ifa.pointee.ifa_next }
            guard let addr = ifa.pointee.ifa_addr, addr.pointee.sa_family == sa_family_t(AF_INET),
                  let mask = ifa.pointee.ifa_netmask else { continue }
            let name = String(cString: ifa.pointee.ifa_name)
            guard name != "lo", name != "lo0" else { continue }
            result.append(NetworkInterfaceInfo(name: name, address: ipString(addr), netmask: ipString(mask)))
        }
        return result
    }

    private static func ipString(_ sa: UnsafeMutablePointer<sockaddr>) -> String {
        sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { sin in
            var addr = sin.pointee.sin_addr
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN))
            return String(cString: buffer)
        }
    }
}

/// Pesquisa SSDP (UPnP) enviada diretamente a um IP (unicast). Não precisa da permissão
/// de multicast do iOS e encontra o endereço real do servidor de fotos da câmara.
public enum SSDP {
    public static func search(host: String, port: UInt16 = 1900, timeout: TimeInterval = 1.5) -> [URL] {
        #if canImport(Glibc)
        let fd = socket(AF_INET, Int32(SOCK_DGRAM.rawValue), 0)
        #else
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        #endif
        guard fd >= 0 else { return [] }
        defer { close(fd) }

        var tv = timeval(tv_sec: 0, tv_usec: 300_000)
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { return [] }

        let targets = ["urn:schemas-upnp-org:service:ContentDirectory:1",
                       "urn:schemas-upnp-org:device:MediaServer:1",
                       "urn:schemas-sony-com:service:ScalarWebAPI:1",
                       "ssdp:all"]
        for st in targets {
            let message = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 1\r\nST: \(st)\r\n\r\n"
            let bytes = Array(message.utf8)
            _ = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    sendto(fd, bytes, bytes.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }

        var locations: [URL] = []
        let deadline = Date().addingTimeInterval(timeout)
        var buffer = [UInt8](repeating: 0, count: 4096)
        while Date() < deadline {
            let n = recv(fd, &buffer, buffer.count, 0)
            guard n > 0 else { continue }
            let text = String(decoding: buffer[0..<n], as: UTF8.self)
            for line in text.components(separatedBy: "\r\n") {
                let parts = line.split(separator: ":", maxSplits: 1)
                guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "location",
                      let url = URL(string: parts[1].trimmingCharacters(in: .whitespaces)) else { continue }
                if !locations.contains(url) { locations.append(url) }
            }
        }
        return locations
    }
}

/// Resultado de procurar a câmara.
public enum LocateResult: Equatable, Sendable {
    /// Encontrada: endereço da descrição UPnP do servidor de fotos.
    case found(URL)
    /// A câmara está no controlo remoto (Smart Remote): endereço da descrição desse serviço.
    case remoteControl(URL)
    /// Nada respondeu.
    case notFound(Diagnosis)
}

public struct Diagnosis: Equatable, Sendable {
    public var interfaces: [NetworkInterfaceInfo]
    public var lastError: String?
    /// O erro indica que o iOS bloqueou o acesso à rede local.
    public var localNetworkBlocked: Bool

    /// Explicação para o utilizador, em português.
    public var message: String {
        var lines: [String] = []
        if localNetworkBlocked {
            lines.append("O iOS está a bloquear o acesso à rede local. Vai a Definições → Privacidade e segurança → Rede local e ativa o SonyConv.")
        }
        let wifi = interfaces.first { $0.name == "en0" } ?? interfaces.first
        if let wifi {
            if wifi.address.hasPrefix("192.168.122.") {
                lines.append("O iPhone está na rede da câmara (IP \(wifi.address)), mas a câmara não respondeu.")
            } else {
                lines.append("O IP do iPhone é \(wifi.address). Na rede da câmara costuma começar por 192.168.122. Confirma em Definições → Wi-Fi que estás ligado à rede DIRECT-….")
            }
        } else {
            lines.append("O iPhone não tem Wi-Fi ligado.")
        }
        if !localNetworkBlocked {
            lines.append("Confirma que a câmara está no ecrã \"Enviar p/ Smartphone\" e que em Definições → Privacidade e segurança → Rede local o SonyConv está ativo.")
        }
        if let lastError, !lastError.isEmpty {
            lines.append("Detalhe: \(lastError)")
        }
        return lines.joined(separator: "\n\n")
    }
}

public struct CameraLocator: Sendable {
    public var configuredURL: URL
    public var ssdpPort: UInt16
    public var timeout: TimeInterval

    public init(configuredURL: URL, ssdpPort: UInt16 = 1900, timeout: TimeInterval = 4) {
        self.configuredURL = configuredURL
        self.ssdpPort = ssdpPort
        self.timeout = timeout
    }

    enum Probe: Sendable {
        case ok
        /// Respondeu, mas é o serviço de controlo remoto e não o das fotos.
        case remote
        case failed(String, localNetworkBlocked: Bool)
    }

    static func isLocalNetworkError(_ error: Error) -> Bool {
        let ns = error as NSError
        let text = "\(ns) \(ns.userInfo)".lowercased()
        if text.contains("local network prohibited") || text.contains("policy denied") { return true }
        // -1009 "sem ligação à Internet" num pedido a um IP local costuma ser o bloqueio da Rede local.
        return ns.domain == NSURLErrorDomain && ns.code == NSURLErrorNotConnectedToInternet
    }

    static func isRemoteDescription(_ data: Data) -> Bool {
        let text = String(decoding: data, as: UTF8.self)
        return text.contains("X_ScalarWebAPI_Service") && !text.contains(":service:ContentDirectory:")
    }

    static func probe(_ url: URL, timeout: TimeInterval, session: URLSession) async -> Probe {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                return isRemoteDescription(data) ? .remote : .ok
            }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            return .failed("HTTP \(code) em \(url.absoluteString)", localNetworkBlocked: false)
        } catch {
            return .failed(error.localizedDescription, localNetworkBlocked: isLocalNetworkError(error))
        }
    }

    /// Hosts onde a câmara pode estar: o configurado, o padrão da Sony e o 1.º IP da sub-rede Wi-Fi.
    func candidateHosts(interfaces: [NetworkInterfaceInfo]) -> [String] {
        var hosts: [String] = []
        func add(_ h: String?) { if let h, !h.isEmpty, !hosts.contains(h) { hosts.append(h) } }
        add(configuredURL.host)
        add("192.168.122.1")
        for i in interfaces where i.name == "en0" { add(i.gatewayGuess) }
        return hosts
    }

    public func locate(session: URLSession = .shared) async -> LocateResult {
        let interfaces = NetworkInterfaceInfo.current()
        let hosts = candidateHosts(interfaces: interfaces)
        let port = ssdpPort
        let timeout = timeout

        // 1) Endereços conhecidos + 2) o que a câmara anunciar por SSDP, tudo em paralelo.
        var candidates: [URL] = [configuredURL]
        for h in hosts {
            if let u = URL(string: "http://\(h):64321/DmsRmtDesc.xml"), !candidates.contains(u) { candidates.append(u) }
        }
        let announced: [URL] = await withTaskGroup(of: [URL].self) { group in
            for h in hosts {
                group.addTask { SSDP.search(host: h, port: port, timeout: 1.5) }
            }
            var all: [URL] = []
            for await urls in group { all.append(contentsOf: urls) }
            return all
        }
        // O que a câmara anuncia tem prioridade sobre os endereços adivinhados.
        for u in announced.reversed() where !candidates.contains(u) { candidates.insert(u, at: 0) }

        let results: [(Int, Probe)] = await withTaskGroup(of: (Int, Probe).self) { group in
            for (i, url) in candidates.enumerated() {
                group.addTask { (i, await CameraLocator.probe(url, timeout: timeout, session: session)) }
            }
            var out: [(Int, Probe)] = []
            for await r in group { out.append(r) }
            return out.sorted { $0.0 < $1.0 }
        }
        for (i, r) in results {
            if case .ok = r { return .found(candidates[i]) }
        }

        // 3) A câmara está no modo de controlo remoto?
        for (i, r) in results {
            if case .remote = r { return .remoteControl(candidates[i]) }
        }
        for h in hosts {
            for port in [61000, 64321] {
                guard let url = URL(string: "http://\(h):\(port)/scalarwebapi_dd.xml") else { continue }
                if case .remote = await CameraLocator.probe(url, timeout: timeout, session: session) { return .remoteControl(url) }
            }
        }

        var lastError: String?
        var blocked = false
        for (_, r) in results {
            if case .failed(let message, let isBlocked) = r {
                if lastError == nil { lastError = message }
                blocked = blocked || isBlocked
            }
        }
        return .notFound(Diagnosis(interfaces: interfaces, lastError: lastError, localNetworkBlocked: blocked))
    }
}
