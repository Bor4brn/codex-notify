import Foundation

public final class SessionIndexResolver {
    private let indexURL: URL
    private let fileManager: FileManager

    public init(
        indexURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/session_index.jsonl", isDirectory: false),
        fileManager: FileManager = .default
    ) {
        self.indexURL = indexURL
        self.fileManager = fileManager
    }

    public func threadTitle(for sessionID: String?) -> String? {
        guard
            let sessionID,
            fileManager.fileExists(atPath: indexURL.path),
            let data = try? Data(contentsOf: indexURL),
            let contents = String(data: data, encoding: .utf8)
        else {
            return nil
        }

        for line in contents.split(whereSeparator: \.isNewline) {
            guard let entry = try? JSONDecoder().decode(SessionIndexEntry.self, from: Data(line.utf8)) else {
                continue
            }

            if entry.id == sessionID {
                return entry.threadName
            }
        }

        return nil
    }
}

private struct SessionIndexEntry: Decodable {
    let id: String
    let threadName: String

    enum CodingKeys: String, CodingKey {
        case id
        case threadName = "thread_name"
    }
}
