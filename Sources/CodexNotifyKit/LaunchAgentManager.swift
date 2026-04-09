import Foundation

public final class LaunchAgentManager {
    public typealias CommandRunner = (_ executableURL: URL, _ arguments: [String]) throws -> Int32

    public let plistURL: URL
    public let label: String
    private let userID: uid_t
    private let commandRunner: CommandRunner

    public init(
        plistURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.codex.notify.plist", isDirectory: false),
        label: String = "com.codex.notify",
        userID: uid_t = getuid(),
        commandRunner: CommandRunner? = nil
    ) {
        self.plistURL = plistURL
        self.label = label
        self.userID = userID
        self.commandRunner = commandRunner ?? LaunchAgentManager.runCommand
    }

    public func sync(isEnabled: Bool, executablePath: String) throws {
        let launchctlURL = URL(fileURLWithPath: "/bin/launchctl", isDirectory: false)
        let domain = "gui/\(userID)"
        let jobLabel = "\(domain)/\(label)"

        if !isEnabled {
            _ = try? commandRunner(launchctlURL, ["bootout", jobLabel])
            if FileManager.default.fileExists(atPath: plistURL.path) {
                try FileManager.default.removeItem(at: plistURL)
            }
            return
        }

        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": Self.programArguments(for: executablePath),
            "RunAtLoad": true,
        ]

        let data = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )

        try FileManager.default.createDirectory(
            at: plistURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: plistURL, options: .atomic)

        _ = try? commandRunner(launchctlURL, ["bootout", jobLabel])
        let bootstrapExitCode = try commandRunner(launchctlURL, ["bootstrap", domain, plistURL.path])
        guard bootstrapExitCode == 0 else {
            throw LaunchAgentError.commandFailed("bootstrap", bootstrapExitCode)
        }
    }

    static func runCommand(executableURL: URL, arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments

        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    static func programArguments(for executablePath: String) -> [String] {
        let executableURL = URL(fileURLWithPath: executablePath, isDirectory: false)
        let macOSDirectoryURL = executableURL.deletingLastPathComponent()
        let contentsDirectoryURL = macOSDirectoryURL.deletingLastPathComponent()
        let bundleURL = contentsDirectoryURL.deletingLastPathComponent()

        guard
            macOSDirectoryURL.lastPathComponent == "MacOS",
            contentsDirectoryURL.lastPathComponent == "Contents",
            bundleURL.pathExtension == "app"
        else {
            return [executablePath]
        }

        return ["/usr/bin/open", bundleURL.path]
    }
}

public enum LaunchAgentError: Error {
    case commandFailed(String, Int32)
}
