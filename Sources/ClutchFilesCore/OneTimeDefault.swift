import Foundation

/// A default the app applies once, on its first run; afterwards the user's own choice stands.
/// A failed attempt is not remembered, so it is retried on the next run.
public struct OneTimeDefault {
    let key: String
    let defaults: UserDefaults

    public init(key: String, defaults: UserDefaults = .standard) {
        self.key = "oneTimeDefault.\(key)"
        self.defaults = defaults
    }

    public func applyIfNeeded(_ apply: () throws -> Void) rethrows {
        guard !defaults.bool(forKey: key) else { return }
        try apply()
        defaults.set(true, forKey: key)
    }
}
