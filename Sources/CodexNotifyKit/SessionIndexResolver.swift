import Foundation

public final class SessionIndexResolver {
    private let indexURL: URL
    private let fileSnapshotProvider: (URL) -> IndexFileSnapshot?
    private var cachedSnapshotKey: IndexFileSnapshotKey?
    private var cachedEntries: [SessionIndexEntry]?

    public convenience init(
        indexURL: URL? = nil,
        fileManager: FileManager = .default
    ) {
        let resolvedIndexURL = indexURL ?? CodexDataLocationResolver(
            settingsStore: SettingsStore(),
            homeDirectoryProvider: { fileManager.homeDirectoryForCurrentUser }
        ).resolve().location.sessionIndexURL

        self.init(
            indexURL: resolvedIndexURL,
            fileSnapshotProvider: Self.defaultFileSnapshotProvider(fileManager: fileManager)
        )
    }

    init(
        indexURL: URL,
        fileSnapshotProvider: @escaping (URL) -> IndexFileSnapshot?
    ) {
        self.indexURL = indexURL
        self.fileSnapshotProvider = fileSnapshotProvider
    }

    public func threadTitle(for sessionID: String?) -> String? {
        guard
            let sessionID
        else {
            return nil
        }

        guard let snapshot = fileSnapshotProvider(indexURL) else {
            cachedSnapshotKey = nil
            cachedEntries = nil
            return nil
        }

        let snapshotKey = IndexFileSnapshotKey(
            modificationDate: snapshot.modificationDate,
            fileSize: snapshot.fileSize,
            fileIdentity: snapshot.fileIdentity
        )

        if cachedSnapshotKey != snapshotKey || cachedEntries == nil {
            guard let contents = snapshot.readContents().flatMap({ String(data: $0, encoding: .utf8) }) else {
                cachedSnapshotKey = nil
                cachedEntries = nil
                return nil
            }

            cachedEntries = contents.split(whereSeparator: \.isNewline).compactMap { line in
                try? JSONDecoder().decode(SessionIndexEntry.self, from: Data(line.utf8))
            }
            cachedSnapshotKey = snapshotKey
        }

        return cachedEntries?.first(where: { $0.id == sessionID })?.threadName
    }

    private static func defaultFileSnapshotProvider(fileManager: FileManager) -> (URL) -> IndexFileSnapshot? {
        { url in
            guard fileManager.fileExists(atPath: url.path) else {
                return nil
            }

            guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
                  let modificationDate = attributes[.modificationDate] as? Date,
                  let fileSize = Self.fileSize(from: attributes[.size]),
                  let fileIdentity = Self.fileIdentity(from: attributes) else {
                return nil
            }

            return IndexFileSnapshot(
                modificationDate: modificationDate,
                fileSize: fileSize,
                fileIdentity: fileIdentity,
                readContents: { try? Data(contentsOf: url) }
            )
        }
    }

    private static func fileIdentity(from attributes: [FileAttributeKey: Any]) -> IndexFileIdentity? {
        guard let fileIdentifier = Self.unsignedInteger(from: attributes[.systemFileNumber]) else {
            return nil
        }

        return IndexFileIdentity(
            volumeIdentifier: Self.unsignedInteger(from: attributes[.systemNumber]),
            fileIdentifier: fileIdentifier
        )
    }

    private static func fileSize(from value: Any?) -> Int64? {
        if let number = value as? NSNumber {
            return number.int64Value
        }
        if let size = value as? Int {
            return Int64(size)
        }
        if let size = value as? Int64 {
            return size
        }
        if let size = value as? UInt64 {
            return Int64(exactly: size)
        }
        return nil
    }

    private static func unsignedInteger(from value: Any?) -> UInt64? {
        if let number = value as? NSNumber {
            return number.uint64Value
        }
        if let value = value as? UInt64 {
            return value
        }
        if let value = value as? UInt {
            return UInt64(value)
        }
        if let value = value as? Int {
            return UInt64(exactly: value)
        }
        if let value = value as? Int64 {
            return UInt64(exactly: value)
        }

        return nil
    }
}

struct IndexFileSnapshot {
    let modificationDate: Date
    let fileSize: Int64
    let fileIdentity: IndexFileIdentity
    let readContents: () -> Data?
}

private struct IndexFileSnapshotKey: Equatable {
    let modificationDate: Date
    let fileSize: Int64
    let fileIdentity: IndexFileIdentity
}

struct IndexFileIdentity: Equatable {
    let volumeIdentifier: UInt64?
    let fileIdentifier: UInt64
}

private struct SessionIndexEntry: Decodable {
    let id: String
    let threadName: String

    enum CodingKeys: String, CodingKey {
        case id
        case threadName = "thread_name"
    }
}
