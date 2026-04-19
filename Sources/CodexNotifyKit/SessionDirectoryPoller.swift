import Foundation

public final class SessionDirectoryPoller {
    private static let sessionIdentifierHeaderMaxBytes = 16 * 1024

    private let rootDirectory: URL
    private let sessionIndexResolver: SessionIndexResolver
    private let calendar: Calendar
    private let now: () -> Date

    private var offsets: [URL: UInt64] = [:]
    private var remainders: [URL: Data] = [:]
    private var sessionIDs: [URL: String] = [:]
    private var pendingReplies: [URL: ParsedReply] = [:]

    public init(
        rootDirectory: URL,
        sessionIndexResolver: SessionIndexResolver? = nil,
        calendar: Calendar = .current,
        now: @escaping () -> Date = Date.init
    ) {
        self.rootDirectory = rootDirectory
        self.sessionIndexResolver = sessionIndexResolver ?? SessionIndexResolver(
            indexURL: rootDirectory
                .deletingLastPathComponent()
                .appendingPathComponent("session_index.jsonl", isDirectory: false)
        )
        self.calendar = calendar
        self.now = now
    }

    public func prime() throws {
        for file in try transcriptFiles() {
            offsets[file] = try fileSize(for: file)
            sessionIDs[file] = try sessionIdentifier(in: file)
        }
    }

    public func poll() throws -> [AgentReplyEvent] {
        let files = try transcriptFiles()
        let fileSet = Set(files)

        offsets.keys
            .filter { !fileSet.contains($0) }
            .forEach {
                offsets.removeValue(forKey: $0)
                remainders.removeValue(forKey: $0)
                sessionIDs.removeValue(forKey: $0)
                pendingReplies.removeValue(forKey: $0)
            }

        var events: [AgentReplyEvent] = []

        for file in files.sorted(by: { $0.path < $1.path }) {
            let resolvedFile = file.resolvingSymlinksInPath()
            let currentSize = try fileSize(for: file)

            guard let existingOffset = offsets[file] else {
                offsets[file] = currentSize
                continue
            }

            if currentSize < existingOffset {
                offsets[file] = 0
                remainders[file] = Data()
                sessionIDs[file] = try sessionIdentifier(in: file)
                pendingReplies[file] = nil
            }

            let offset = offsets[file] ?? 0
            guard currentSize > offset else {
                continue
            }

            let appendedData = try read(from: file, startingAt: offset)
            offsets[file] = currentSize

            var buffer = remainders[file] ?? Data()
            buffer.append(appendedData)

            let chunks = buffer.split(separator: 0x0A, omittingEmptySubsequences: false)
            let endedWithNewline = buffer.last == 0x0A
            let completeChunks = endedWithNewline ? chunks[0...] : chunks.dropLast()

            func emit(_ reply: ParsedReply) {
                let sessionID = sessionIDs[file]
                let threadTitle = sessionIndexResolver.threadTitle(for: sessionID)

                events.append(
                    AgentReplyEvent(
                        timestamp: reply.timestamp,
                        phase: reply.phase,
                        message: reply.message,
                        sessionID: sessionID,
                        threadTitle: threadTitle,
                        transcriptURL: resolvedFile
                    )
                )
            }

            for chunk in completeChunks {
                guard !chunk.isEmpty else {
                    continue
                }

                let line = String(decoding: chunk, as: UTF8.self)

                if let sessionID = SessionTranscriptParser.sessionIdentifier(line: line) {
                    sessionIDs[file] = sessionID
                    continue
                }

                if let reply = SessionTranscriptParser.parseCompletedReply(line: line) {
                    pendingReplies[file] = nil
                    emit(reply)
                    continue
                }

                if let completion = SessionTranscriptParser.parseTaskCompletion(line: line) {
                    if let pendingReply = pendingReplies[file] {
                        emit(
                            ParsedReply(
                                timestamp: completion.timestamp,
                                phase: pendingReply.phase,
                                message: completion.lastAgentMessage,
                                source: .taskComplete
                            )
                        )
                        pendingReplies[file] = nil
                    }
                    continue
                }

                if let reply = SessionTranscriptParser.parseInProgressReply(line: line) {
                    pendingReplies[file] = reply
                }
            }

            if endedWithNewline {
                remainders[file] = Data()
            } else {
                remainders[file] = chunks.last.map { Data($0) } ?? Data()
            }
        }

        return events
    }

    private func transcriptFiles() throws -> [URL] {
        let directories = try dayDirectories()
        let fileManager = FileManager.default

        return directories.flatMap { directory -> [URL] in
            guard let enumerator = fileManager.enumerator(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else {
                return []
            }

            return enumerator.compactMap { element -> URL? in
                guard let url = element as? URL else {
                    return nil
                }

                guard
                    (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                    url.pathExtension == "jsonl"
                else {
                    return nil
                }

                return url
            }
        }
    }

    private func dayDirectories() throws -> [URL] {
        let today = now()
        let dates = [today, calendar.date(byAdding: .day, value: -1, to: today)].compactMap { $0 }

        return dates.map { date in
            let components = calendar.dateComponents([.year, .month, .day], from: date)

            return rootDirectory
                .appendingPathComponent(String(format: "%04d", components.year ?? 0), isDirectory: true)
                .appendingPathComponent(String(format: "%02d", components.month ?? 0), isDirectory: true)
                .appendingPathComponent(String(format: "%02d", components.day ?? 0), isDirectory: true)
        }
        .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func read(from url: URL, startingAt offset: UInt64) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer {
            try? handle.close()
        }

        try handle.seek(toOffset: offset)
        return try handle.readToEnd() ?? Data()
    }

    private func fileSize(for url: URL) throws -> UInt64 {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        return UInt64(values.fileSize ?? 0)
    }

    private func sessionIdentifier(in url: URL) throws -> String? {
        guard let contents = try? readSessionHeader(from: url) else {
            return nil
        }

        for line in contents.split(whereSeparator: \.isNewline) {
            if let sessionID = SessionTranscriptParser.sessionIdentifier(line: String(line)) {
                return sessionID
            }
        }

        return nil
    }

    private func readSessionHeader(from url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer {
            try? handle.close()
        }

        let headerData = try handle.read(upToCount: Self.sessionIdentifierHeaderMaxBytes) ?? Data()
        return String(decoding: headerData, as: UTF8.self)
    }
}
