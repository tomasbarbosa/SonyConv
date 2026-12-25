import Foundation

/// Lembra os ficheiros já importados, para não os duplicar na galeria.
public final class ImportHistory: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String
    private let lock = NSLock()
    private var keys: Set<String>

    public init(defaults: UserDefaults = .standard, key: String = "sonyconv.importedKeys") {
        self.defaults = defaults
        self.key = key
        self.keys = Set(defaults.stringArray(forKey: key) ?? [])
    }

    public func contains(_ media: CameraMedia) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return keys.contains(media.historyKey)
    }

    public func markImported(_ media: CameraMedia) {
        lock.lock(); defer { lock.unlock() }
        keys.insert(media.historyKey)
        defaults.set(Array(keys), forKey: key)
    }

    /// Impressão digital (SHA-256) das fotos guardadas logo ao disparar: a câmara dá-lhes outro nome,
    /// por isso só o conteúdo permite não as duplicar numa importação posterior.
    public func contains(digest: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return keys.contains(Self.digestPrefix + digest)
    }

    public func markSaved(digest: String) {
        lock.lock(); defer { lock.unlock() }
        keys.insert(Self.digestPrefix + digest)
        defaults.set(Array(keys), forKey: key)
    }

    private static let digestPrefix = "sha256:"

    public func reset() {
        lock.lock(); defer { lock.unlock() }
        keys.removeAll()
        defaults.removeObject(forKey: key)
    }

    public var count: Int {
        lock.lock(); defer { lock.unlock() }
        return keys.filter { !$0.hasPrefix(Self.digestPrefix) }.count
    }
}
