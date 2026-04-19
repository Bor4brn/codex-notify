import Foundation

public final class SettingsStore {
    private enum Key {
        static let launchAtLoginEnabled = "launchAtLoginEnabled"
        static let privacyModeEnabled = "privacyModeEnabled"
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
}
