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

    public func reset() {
        lock.lock(); defer { lock.unlock() }
        keys.removeAll()
        defaults.removeObject(forKey: key)
    }

    public var count: Int {
        lock.lock(); defer { lock.unlock() }
        return keys.count
    }
}
