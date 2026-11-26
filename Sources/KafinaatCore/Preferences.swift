import Foundation

@MainActor
public final class Preferences: PreferencesStoring {
    fileprivate enum Keys {
        static let rememberLastDuration = "rememberLastDuration"
        static let lastDuration = "lastDuration"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var rememberLastDuration: Bool {
        get {
            // On by default so the "Last" capsule works out of the box.
            defaults.object(forKey: Keys.rememberLastDuration) == nil
                ? true
                : defaults.bool(forKey: Keys.rememberLastDuration)
        }
        set {
            defaults.set(newValue, forKey: Keys.rememberLastDuration)
            if !newValue {
                defaults.removeObject(forKey: Keys.lastDuration)
            }
        }
    }

    public var lastDuration: SessionDuration? {
        get {
            guard rememberLastDuration,
                  let data = defaults.data(forKey: Keys.lastDuration),
                  let decoded = try? JSONDecoder().decode(SessionDuration.self, from: data),
                  Self.isValid(decoded)
            else {
                return nil
            }
            return decoded
        }
        set {
            guard rememberLastDuration else { return }
            guard let newValue else {
                defaults.removeObject(forKey: Keys.lastDuration)
                return
            }
            guard Self.isValid(newValue),
                  let data = try? JSONEncoder().encode(newValue)
            else {
                return
            }
            defaults.set(data, forKey: Keys.lastDuration)
        }
    }

    private static func isValid(_ duration: SessionDuration) -> Bool {
        switch duration {
        case .minutes30, .hour1, .hours2, .hours4, .indefinite:
            return true
        case .custom(let minutes):
            return SessionDuration.customMinutesRange.contains(minutes)
        }
    }
}
