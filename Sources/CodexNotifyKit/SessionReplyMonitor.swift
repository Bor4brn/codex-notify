import Foundation

public actor SessionReplyMonitor {
    public enum Status: Equatable, Sendable {
        case watchingNormally
        case sessionFolderMissing
        case pollingError(String)
    }

    public struct Update: Equatable, Sendable {
        public let status: Status
        public let replies: [AgentReplyEvent]

        public init(status: Status, replies: [AgentReplyEvent]) {
            self.status = status
            self.replies = replies
        }
    }

    public typealias PollReplies = @Sendable () throws -> [AgentReplyEvent]
    public typealias Prime = @Sendable () throws -> Void
    public typealias FileExists = @Sendable (URL) -> Bool
    public typealias Wait = @Sendable (Duration) async throws -> Void
    public typealias UpdateHandler = @Sendable (Update) async -> Void

    private let sessionRootDirectory: URL
    private let prime: Prime
    private let pollReplies: PollReplies
    private let fileExists: FileExists
    private let interval: Duration
    private let wait: Wait

    private var pollingTask: Task<Void, Never>?
    private var desiredOnUpdate: UpdateHandler?
    private var isPrimed = false
    private var nextRunID = 0
    private var activeRunID: Int?

    private final class OwnedPoller: @unchecked Sendable {
        let value: SessionDirectoryPoller

        init(_ value: SessionDirectoryPoller) {
            self.value = value
        }
    }

    package init(
        sessionRootDirectory: URL,
        poller: @escaping @Sendable () -> SessionDirectoryPoller,
        interval: Duration = .milliseconds(250),
        fileExists: @escaping FileExists = { FileManager.default.fileExists(atPath: $0.path) },
        wait: @escaping Wait = { duration in
            try await Task.sleep(for: duration)
        }
    ) {
        let ownedPoller = OwnedPoller(poller())

        self.sessionRootDirectory = sessionRootDirectory
        self.interval = interval
        self.prime = {
            try ownedPoller.value.prime()
        }
        self.pollReplies = {
            try ownedPoller.value.poll()
        }
        self.fileExists = fileExists
        self.wait = wait
    }

    public init(
        sessionRootDirectory: URL,
        interval: Duration = .milliseconds(250),
        prime: @escaping Prime = {},
        pollReplies: @escaping PollReplies,
        fileExists: @escaping FileExists = { FileManager.default.fileExists(atPath: $0.path) },
        wait: @escaping Wait = { duration in
            try await Task.sleep(for: duration)
        }
    ) {
        self.sessionRootDirectory = sessionRootDirectory
        self.interval = interval
        self.prime = prime
        self.pollReplies = pollReplies
        self.fileExists = fileExists
        self.wait = wait
    }

    public func start(onUpdate: @escaping UpdateHandler) {
        desiredOnUpdate = onUpdate

        guard pollingTask == nil else {
            return
        }

        launchPollingTask()
    }

    public func stop() async {
        desiredOnUpdate = nil
        pollingTask?.cancel()
    }

    private func launchPollingTask() {
        nextRunID += 1
        let runID = nextRunID
        activeRunID = runID

        pollingTask = Task { [weak self] in
            await Task.yield()
            guard let self else {
                return
            }

            await self.runLoop(runID: runID)
            await self.finishRun(runID: runID)
        }
    }

    private func runLoop(runID: Int) async {
        while !Task.isCancelled {
            let update = pollUpdate()

            guard activeRunID == runID else {
                break
            }

            if let desiredOnUpdate {
                await desiredOnUpdate(update)
            }

            if Task.isCancelled || activeRunID != runID {
                break
            }

            do {
                try await wait(interval)
            } catch is CancellationError {
                break
            } catch {
                break
            }
        }
    }

    private func finishRun(runID: Int) {
        guard activeRunID == runID else {
            return
        }

        pollingTask = nil
        activeRunID = nil

        if desiredOnUpdate != nil {
            launchPollingTask()
        }
    }

    private func pollUpdate() -> Update {
        guard fileExists(sessionRootDirectory) else {
            isPrimed = false
            return Update(status: .sessionFolderMissing, replies: [])
        }

        do {
            if !isPrimed {
                try prime()
                isPrimed = true
            }

            return Update(status: .watchingNormally, replies: try pollReplies())
        } catch {
            isPrimed = false
            return Update(status: .pollingError(error.localizedDescription), replies: [])
        }
    }
}
