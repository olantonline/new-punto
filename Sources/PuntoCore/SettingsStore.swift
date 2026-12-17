import Foundation

/// Persists PuntoSettings in UserDefaults.
public final class SettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "com.newpunto.settings.v1"
    private let lock = NSLock()
    private var cached: PuntoSettings

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(PuntoSettings.self, from: data) {
            self.cached = decoded
        } else {
            self.cached = PuntoSettings()
        }
    }

    public var current: PuntoSettings {
        lock.lock()
        defer { lock.unlock() }
        return cached
    }

    public func update(_ transform: (inout PuntoSettings) -> Void) {
        lock.lock()
        var next = cached
        transform(&next)
        cached = next
        if let data = try? JSONEncoder().encode(next) {
            defaults.set(data, forKey: key)
        }
        lock.unlock()
    }
}
