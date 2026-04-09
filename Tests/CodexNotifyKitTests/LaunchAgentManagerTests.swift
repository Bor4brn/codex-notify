import Foundation
import Testing
@testable import CodexNotifyKit

@Test
func createsLaunchAgentPlistWhenEnabled() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let plistURL = root.appendingPathComponent("com.codex.notify.plist")
    var commands: [[String]] = []
    let manager = LaunchAgentManager(
        plistURL: plistURL,
        userID: 501,
        commandRunner: { _, arguments in
            commands.append(arguments)
            return 0
        }
    )

    try manager.sync(
        isEnabled: true,
        executablePath: "/Applications/Codex Notify.app/Contents/MacOS/CodexNotify"
    )

    let data = try Data(contentsOf: plistURL)
    let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    let programArguments = try #require(plist["ProgramArguments"] as? [String])

    #expect(plist["Label"] as? String == "com.codex.notify")
    #expect(programArguments == ["/usr/bin/open", "/Applications/Codex Notify.app"])
    #expect(plist["RunAtLoad"] as? Bool == true)
    #expect(commands == [
        ["bootout", "gui/501/com.codex.notify"],
        ["bootstrap", "gui/501", plistURL.path],
    ])
}

@Test
func removesLaunchAgentPlistWhenDisabled() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let plistURL = root.appendingPathComponent("com.codex.notify.plist")
    var commands: [[String]] = []
    let manager = LaunchAgentManager(
        plistURL: plistURL,
        userID: 501,
        commandRunner: { _, arguments in
            commands.append(arguments)
            return 0
        }
    )

    try manager.sync(
        isEnabled: true,
        executablePath: "/Applications/Codex Notify.app/Contents/MacOS/CodexNotify"
    )
    try manager.sync(
        isEnabled: false,
        executablePath: "/Applications/Codex Notify.app/Contents/MacOS/CodexNotify"
    )

    #expect(!FileManager.default.fileExists(atPath: plistURL.path))
    #expect(commands == [
        ["bootout", "gui/501/com.codex.notify"],
        ["bootstrap", "gui/501", plistURL.path],
        ["bootout", "gui/501/com.codex.notify"],
    ])
}

@Test
func rewritesStaleExecutablePathsWhenEnabledAgain() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let plistURL = root.appendingPathComponent("com.codex.notify.plist")
    var commands: [[String]] = []
    let manager = LaunchAgentManager(
        plistURL: plistURL,
        userID: 501,
        commandRunner: { _, arguments in
            commands.append(arguments)
            return 0
        }
    )

    try manager.sync(
        isEnabled: true,
        executablePath: "/Old/Codex Notify.app/Contents/MacOS/CodexNotify"
    )
    try manager.sync(
        isEnabled: true,
        executablePath: "/New/Codex Notify.app/Contents/MacOS/CodexNotify"
    )

    let data = try Data(contentsOf: plistURL)
    let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    let programArguments = try #require(plist["ProgramArguments"] as? [String])

    #expect(programArguments == ["/usr/bin/open", "/New/Codex Notify.app"])
    #expect(commands == [
        ["bootout", "gui/501/com.codex.notify"],
        ["bootstrap", "gui/501", plistURL.path],
        ["bootout", "gui/501/com.codex.notify"],
        ["bootstrap", "gui/501", plistURL.path],
    ])
}

@Test
func keepsRawExecutablePathsWhenAppBundleCannotBeDerived() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let plistURL = root.appendingPathComponent("com.codex.notify.plist")
    let manager = LaunchAgentManager(
        plistURL: plistURL,
        userID: 501,
        commandRunner: { _, _ in 0 }
    )

    try manager.sync(
        isEnabled: true,
        executablePath: "/tmp/CodexNotify"
    )

    let data = try Data(contentsOf: plistURL)
    let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    let programArguments = try #require(plist["ProgramArguments"] as? [String])

    #expect(programArguments == ["/tmp/CodexNotify"])
}
