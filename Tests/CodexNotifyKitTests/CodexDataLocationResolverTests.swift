import Foundation
import Testing
@testable import CodexNotifyKit

@Test
func resolvesHomeDirectoryFallbackWhenNoOverrideExists() {
    let fixture = SettingsFixture()
    defer { fixture.cleanup() }

    let resolver = CodexDataLocationResolver(
        arguments: ["CodexNotify"],
        environment: [:],
        settingsStore: fixture.settingsStore,
        homeDirectoryProvider: {
            URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        }
    )

    let resolved = resolver.resolve()
    #expect(resolved.source == .defaultLocation)
    #expect(resolved.location.codexHomeDirectory.path == "/Users/tester/.codex")
    #expect(resolved.location.sessionRootDirectory.path == "/Users/tester/.codex/sessions")
    #expect(resolved.location.sessionIndexURL.path == "/Users/tester/.codex/session_index.jsonl")
}

@Test
func prefersStoredCodexHomePathOverHomeDirectoryFallback() {
    let fixture = SettingsFixture()
    defer { fixture.cleanup() }
    fixture.settingsStore.codexHomePath = "/Volumes/Data/stored-codex-home"

    let resolver = CodexDataLocationResolver(
        arguments: ["CodexNotify"],
        environment: [:],
        settingsStore: fixture.settingsStore,
        homeDirectoryProvider: {
            URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        }
    )

    let resolved = resolver.resolve()
    #expect(resolved.source == .settings)
    #expect(resolved.location.codexHomeDirectory.path == "/Volumes/Data/stored-codex-home")
}

@Test
func prefersEnvironmentOverrideOverStoredSetting() {
    let fixture = SettingsFixture()
    defer { fixture.cleanup() }
    fixture.settingsStore.codexHomePath = "/Volumes/Data/stored-codex-home"

    let resolver = CodexDataLocationResolver(
        arguments: ["CodexNotify"],
        environment: ["CODEX_HOME": "/Volumes/Data/env-codex-home"],
        settingsStore: fixture.settingsStore,
        homeDirectoryProvider: {
            URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        }
    )

    let resolved = resolver.resolve()
    #expect(resolved.source == .environment)
    #expect(resolved.location.codexHomeDirectory.path == "/Volumes/Data/env-codex-home")
}

@Test
func supportsCodexHomeArgumentAndNormalizesSessionsPathInput() {
    let fixture = SettingsFixture()
    defer { fixture.cleanup() }

    let resolver = CodexDataLocationResolver(
        arguments: [
            "CodexNotify",
            "--codex-home",
            "/Volumes/Data/custom-codex-home/sessions",
        ],
        environment: [:],
        settingsStore: fixture.settingsStore,
        homeDirectoryProvider: {
            URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        }
    )

    let resolved = resolver.resolve()
    #expect(resolved.source == .commandLineArgument)
    #expect(resolved.location.codexHomeDirectory.path == "/Volumes/Data/custom-codex-home")
    #expect(resolved.location.sessionRootDirectory.path == "/Volumes/Data/custom-codex-home/sessions")
}

private struct SettingsFixture {
    let suiteName = "CodexNotify.CodexDataLocationResolverTests.\(UUID().uuidString)"
    let settingsStore: SettingsStore

    init() {
        let userDefaults = UserDefaults(suiteName: suiteName)!
        userDefaults.removePersistentDomain(forName: suiteName)
        settingsStore = SettingsStore(userDefaults: userDefaults)
    }

    func cleanup() {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }
}
