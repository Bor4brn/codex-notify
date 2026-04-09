import Foundation

public final class SettingsStore {
    private enum Key {
        static let launchAtLoginEnabled = "launchAtLoginEnabled"
    }

    private let userDefaults: UserDefaults

    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        userDefaults.register(defaults: [
            Key.launchAtLoginEnabled: true,
        ])
    }

    public var launchAtLoginEnabled: Bool {
        get { userDefaults.bool(forKey: Key.launchAtLoginEnabled) }
        set { userDefaults.set(newValue, forKey: Key.launchAtLoginEnabled) }
    }
}
