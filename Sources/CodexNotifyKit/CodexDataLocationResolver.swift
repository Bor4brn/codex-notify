import Foundation

public struct CodexDataLocation: Equatable, Sendable {
    public let codexHomeDirectory: URL

    public init(codexHomeDirectory: URL) {
        self.codexHomeDirectory = codexHomeDirectory.standardizedFileURL
    }

    public init(sessionRootDirectory: URL) {
        let standardizedDirectory = sessionRootDirectory.standardizedFileURL
        if standardizedDirectory.lastPathComponent == "sessions" {
            self.init(codexHomeDirectory: standardizedDirectory.deletingLastPathComponent())
        } else {
            self.init(codexHomeDirectory: standardizedDirectory)
        }
    }

    public var sessionRootDirectory: URL {
        codexHomeDirectory.appendingPathComponent("sessions", isDirectory: true)
    }

    public var sessionIndexURL: URL {
        codexHomeDirectory.appendingPathComponent("session_index.jsonl", isDirectory: false)
    }
}

public struct ResolvedCodexDataLocation: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        case commandLineArgument
        case environment
        case settings
        case defaultLocation
    }

    public let location: CodexDataLocation
    public let source: Source
}

public struct CodexDataLocationResolver {
    private let arguments: [String]
    private let environment: [String: String]
    private let settingsStore: SettingsStore?
    private let homeDirectoryProvider: () -> URL

    public init(
        arguments: [String] = CommandLine.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        settingsStore: SettingsStore? = SettingsStore(),
        homeDirectoryProvider: @escaping () -> URL = { FileManager.default.homeDirectoryForCurrentUser }
    ) {
        self.arguments = arguments
        self.environment = environment
        self.settingsStore = settingsStore
        self.homeDirectoryProvider = homeDirectoryProvider
    }

    public func resolve() -> ResolvedCodexDataLocation {
        if let path = commandLineCodexHomePath(), let location = location(from: path) {
            return ResolvedCodexDataLocation(location: location, source: .commandLineArgument)
        }

        if let path = environment["CODEX_HOME"], let location = location(from: path) {
            return ResolvedCodexDataLocation(location: location, source: .environment)
        }

        if let path = settingsStore?.codexHomePath, let location = location(from: path) {
            return ResolvedCodexDataLocation(location: location, source: .settings)
        }

        let fallbackLocation = CodexDataLocation(
            codexHomeDirectory: homeDirectoryProvider().appendingPathComponent(".codex", isDirectory: true)
        )
        return ResolvedCodexDataLocation(location: fallbackLocation, source: .defaultLocation)
    }

    private func commandLineCodexHomePath() -> String? {
        if let inlineArgument = arguments.first(where: { $0.hasPrefix("--codex-home=") }) {
            return String(inlineArgument.dropFirst("--codex-home=".count))
        }

        guard let flagIndex = arguments.firstIndex(of: "--codex-home") else {
            return nil
        }

        let valueIndex = arguments.index(after: flagIndex)
        guard valueIndex < arguments.endIndex else {
            return nil
        }

        return arguments[valueIndex]
    }

    private func location(from rawPath: String) -> CodexDataLocation? {
        let trimmedPath = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty else {
            return nil
        }

        let expandedPath = NSString(string: trimmedPath).expandingTildeInPath
        let url = URL(fileURLWithPath: expandedPath, isDirectory: true).standardizedFileURL

        if url.lastPathComponent == "session_index.jsonl" {
            return CodexDataLocation(codexHomeDirectory: url.deletingLastPathComponent())
        }

        return CodexDataLocation(sessionRootDirectory: url)
    }
}
