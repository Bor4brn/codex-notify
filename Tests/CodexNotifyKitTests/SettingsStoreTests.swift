import Foundation
import Testing
@testable import CodexNotifyKit

@Test
func persistsOnlyLaunchAtLoginWithoutRewritingLegacyNotificationKeys() {
    let suiteName = "CodexNotify.SettingsStoreTests.\(UUID().uuidString)"
    let userDefaults = UserDefaults(suiteName: suiteName)!
    defer {
        userDefaults.removePersistentDomain(forName: suiteName)
    }

    userDefaults.set(false, forKey: "notificationsEnabled")
    userDefaults.set(false, forKey: "commentaryNotificationsEnabled")
    userDefaults.set(false, forKey: "finalAnswerNotificationsEnabled")
    userDefaults.set(false, forKey: "launchAtLoginEnabled")

    let store = SettingsStore(userDefaults: userDefaults)
    #expect(!store.launchAtLoginEnabled)
    #expect(!userDefaults.bool(forKey: "notificationsEnabled"))
    #expect(!userDefaults.bool(forKey: "commentaryNotificationsEnabled"))
    #expect(!userDefaults.bool(forKey: "finalAnswerNotificationsEnabled"))

    store.launchAtLoginEnabled = true

    let reloadedStore = SettingsStore(userDefaults: userDefaults)
    #expect(reloadedStore.launchAtLoginEnabled)
    #expect(!userDefaults.bool(forKey: "notificationsEnabled"))
    #expect(!userDefaults.bool(forKey: "commentaryNotificationsEnabled"))
    #expect(!userDefaults.bool(forKey: "finalAnswerNotificationsEnabled"))
}

@Test
func defaultsPrivacyModeToDisabledAndPersistsToggles() {
    let suiteName = "CodexNotify.SettingsStoreTests.\(UUID().uuidString)"
    let userDefaults = UserDefaults(suiteName: suiteName)!
    defer {
        userDefaults.removePersistentDomain(forName: suiteName)
    }

    let store = SettingsStore(userDefaults: userDefaults)
    #expect(store.privacyModeEnabled == false)

    store.privacyModeEnabled = true

    let reloadedStore = SettingsStore(userDefaults: userDefaults)
    #expect(reloadedStore.privacyModeEnabled == true)
}

@Test
func persistsOptionalCodexHomePath() {
    let suiteName = "CodexNotify.SettingsStoreTests.\(UUID().uuidString)"
    let userDefaults = UserDefaults(suiteName: suiteName)!
    defer {
        userDefaults.removePersistentDomain(forName: suiteName)
    }

    let store = SettingsStore(userDefaults: userDefaults)
    #expect(store.codexHomePath == nil)

    store.codexHomePath = "/Volumes/Data/custom-codex-home"

    let reloadedStore = SettingsStore(userDefaults: userDefaults)
    #expect(reloadedStore.codexHomePath == "/Volumes/Data/custom-codex-home")

    reloadedStore.codexHomePath = nil
    #expect(store.codexHomePath == nil)
}
