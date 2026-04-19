import Foundation

public final class SettingsStore {
    private enum Key {
        static let launchAtLoginEnabled = "launchAtLoginEnabled"
        static let privacyModeEnabled = "privacyModeEnabled"
        static let codexHomePath = "codexHomePath"
    }

    private let userDefaults: UserDefaults

    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        userDefaults.register(defaults: [
            Key.launchAtLoginEnabled: true,
            Key.privacyModeEnabled: false,
        ])
    }

    public var launchAtLoginEnabled: Bool {
        get { userDefaults.bool(forKey: Key.launchAtLoginEnabled) }
        set { userDefaults.set(newValue, forKey: Key.launchAtLoginEnabled) }
    }

    public var privacyModeEnabled: Bool {
        get { userDefaults.bool(forKey: Key.privacyModeEnabled) }
        set { userDefaults.set(newValue, forKey: Key.privacyModeEnabled) }
    }

    public var codexHomePath: String? {
        get { userDefaults.string(forKey: Key.codexHomePath) }
        set {
            if let newValue {
                userDefaults.set(newValue, forKey: Key.codexHomePath)
            } else {
                userDefaults.removeObject(forKey: Key.codexHomePath)
            }
        }
    }
}
