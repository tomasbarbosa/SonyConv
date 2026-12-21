import Foundation
import NetworkExtension
import Security

/// Liga o iPhone ao Wi-Fi da câmara com NEHotspotConfiguration.
///
/// Requer a permissão "Hotspot Configuration". Se a conta Apple usada para assinar a app
/// não a permitir (contas gratuitas, em geral), devolve `.unavailable` e a app passa ao modo manual.
enum WiFiJoiner {
    enum Result: Equatable {
        case joined
        case alreadyConnected
        case denied
        case invalidPassword
        case unavailable(String)
    }

    static func join(ssid: String, password: String) async -> Result {
        let configuration = password.isEmpty
            ? NEHotspotConfiguration(ssid: ssid)
            : NEHotspotConfiguration(ssid: ssid, passphrase: password, isWEP: false)
        configuration.joinOnce = false
        do {
            try await NEHotspotConfigurationManager.shared.apply(configuration)
            return .joined
        } catch let error as NSError where error.domain == NEHotspotConfigurationErrorDomain {
            switch error.code {
            case NEHotspotConfigurationError.Code.alreadyAssociated.rawValue:
                return .alreadyConnected
            case NEHotspotConfigurationError.Code.userDenied.rawValue:
                return .denied
            case NEHotspotConfigurationError.Code.invalidWPAPassphrase.rawValue,
                 NEHotspotConfigurationError.Code.invalidWEPPassphrase.rawValue:
                return .invalidPassword
            default:
                return .unavailable(error.localizedDescription)
            }
        } catch {
            return .unavailable(error.localizedDescription)
        }
    }
}

/// Guarda a palavra-passe do Wi-Fi da câmara no Keychain (cifrada pelo iOS).
enum KeychainStore {
    private static let service = "com.sonyconv.camera-wifi"

    static func password(for account: String = "default") -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let value = String(data: data, encoding: .utf8) else { return "" }
        return value
    }

    static func setPassword(_ value: String, for account: String = "default") {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var attributes = base
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }
}
