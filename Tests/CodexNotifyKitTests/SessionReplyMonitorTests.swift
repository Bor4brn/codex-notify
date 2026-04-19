import Foundation
import Testing
@testable import CodexNotifyKit

@Test
func startPrimesThenDeliversRepliesFromBackgroundPollingLoop() async throws {
    let recorder = MonitorUpdateRecorder()
    let waitStrategy = TestWaitStrategy()
    let callOrder = SynchronizedBuffer<String>()
    let reply = AgentReplyEvent(
        timestamp: "2026-04-10T12:00:00Z",
        phase: .finalAnswer,
        message: "reply from monitor"
    )

    let monitor = SessionReplyMonitor(
        sessionRootDirectory: URL(fileURLWithPath: "/tmp/codex-sessions", isDirectory: true),
        prime: {
            callOrder.append("prime")
        },
        pollReplies: {
            callOrder.append("poll")
            return [reply]
        },
        fileExists: { _ in true },
        wait: waitStrategy.wait
    )

    await monitor.start { update in
        await recorder.record(update)
    }

    let update = await recorder.nextUpdate()
    #expect(callOrder.snapshot() == ["prime", "poll"])
    #expect(update.status == .watchingNormally)
    #expect(update.replies == [reply])

    await monitor.stop()
    #expect(await recorder.count == 1)
    #expect(waitStrategy.waitCallCount == 1)
}

@Test
func startReportsMissingSessionFolderWithoutPriming() async throws {
    let recorder = MonitorUpdateRecorder()
    let waitStrategy = TestWaitStrategy()
    let primeCount = Counter()
    let pollCount = Counter()

    let monitor = SessionReplyMonitor(
        sessionRootDirectory: URL(fileURLWithPath: "/tmp/missing-sessions", isDirectory: true),
        prime: {
            _ = primeCount.increment()
        },
        pollReplies: {
            _ = pollCount.increment()
            return []
        },
        fileExists: { _ in false },
        wait: waitStrategy.wait
    )

    await monitor.start { update in
        await recorder.record(update)
    }

    let update = await recorder.nextUpdate()
    #expect(update.status == .sessionFolderMissing)
    #expect(update.replies.isEmpty)
    #expect(primeCount.value == 0)
    #expect(pollCount.value == 0)

    await monitor.stop()
    #expect(waitStrategy.waitCallCount == 1)
}

@Test
func startReportsPollingErrorWhenPrimingFails() async throws {
    let recorder = MonitorUpdateRecorder()
    let waitStrategy = TestWaitStrategy()
    let pollCount = Counter()

    let monitor = SessionReplyMonitor(
        sessionRootDirectory: URL(fileURLWithPath: "/tmp/codex-sessions", isDirectory: true),
        prime: {
            throw Failure.expected
        },
        pollReplies: {
            _ = pollCount.increment()
            return []
        },
        fileExists: { _ in true },
        wait: waitStrategy.wait
    )

    await monitor.start { update in
        await recorder.record(update)
    }

    let update = await recorder.nextUpdate()
    #expect(update.status == .pollingError(Failure.expected.localizedDescription))
    #expect(update.replies.isEmpty)
    #expect(pollCount.value == 0)

    await monitor.stop()
}

@Test
func startReportsPollingErrorWhenPollingFails() async throws {
    let recorder = MonitorUpdateRecorder()
    let waitStrategy = TestWaitStrategy()

    let monitor = SessionReplyMonitor(
        sessionRootDirectory: URL(fileURLWithPath: "/tmp/codex-sessions", isDirectory: true),
        prime: {},
        pollReplies: {
            throw Failure.expected
        },
        fileExists: { _ in true },
        wait: waitStrategy.wait
    )

    await monitor.start { update in
        await recorder.record(update)
    }

    let update = await recorder.nextUpdate()
    #expect(update.status == .pollingError(Failure.expected.localizedDescription))
    #expect(update.replies.isEmpty)

    await monitor.stop()
}

@MainActor
@Test
func startDoesNotPollInlineOnMainActorPath() async throws {
    let recorder = MonitorUpdateRecorder()
    let waitStrategy = TestWaitStrategy()
    let pollCount = Counter()
    let pollThreads = SynchronizedBuffer<Bool>()
    let prime: @Sendable () throws -> Void = {}
    let pollReplies: @Sendable () throws -> [AgentReplyEvent] = {
        pollThreads.append(Thread.isMainThread)
        _ = pollCount.increment()
        return []
    }
    let fileExists: @Sendable (URL) -> Bool = { _ in true }

    let monitor = SessionReplyMonitor(
        sessionRootDirectory: URL(fileURLWithPath: "/tmp/codex-sessions", isDirectory: true),
        prime: prime,
        pollReplies: pollReplies,
        fileExists: fileExists,
        wait: waitStrategy.wait
    )

    await monitor.start { update in
        await recorder.record(update)
    }

    let update = await recorder.nextUpdate()
    #expect(update.status == .watchingNormally)
    #expect(pollCount.value == 1)
    #expect(pollThreads.snapshot() == [false])

    await monitor.stop()
}

@Test
func stopReturnsWhileUpdateHandlerIsSuspended() async throws {
    let enteredGate = AsyncGate()
    let releaseGate = AsyncGate()
    let stopCompleted = AsyncFlag()
    let waitStrategy = TestWaitStrategy()
    let monitor = SessionReplyMonitor(
        sessionRootDirectory: URL(fileURLWithPath: "/tmp/codex-sessions", isDirectory: true),
        prime: {},
        pollReplies: {
            [
                AgentReplyEvent(
                    timestamp: "2026-04-10T12:00:00Z",
                    phase: .commentary,
                    message: "blocked callback"
                )
            ]
        },
        fileExists: { _ in true },
        wait: waitStrategy.wait
    )

    await monitor.start { _ in
        await enteredGate.open()
        await releaseGate.wait()
    }

    await enteredGate.wait()

    let stopTask = Task {
        await monitor.stop()
        await stopCompleted.markSet()
    }

    for _ in 0..<20 {
        await Task.yield()
    }

    #expect(await stopCompleted.isSet)

    await releaseGate.open()
    _ = await stopTask.result
}

@Test
func updateCallbacksRemainSerializedWhileEarlierHandlerIsSuspended() async throws {
    let firstEntered = AsyncGate()
    let releaseFirst = AsyncGate()
    let events = SynchronizedBuffer<String>()
    let waitStrategy = TestWaitStrategy()
    let counter = Counter()

    let monitor = SessionReplyMonitor(
        sessionRootDirectory: URL(fileURLWithPath: "/tmp/codex-sessions", isDirectory: true),
        prime: {},
        pollReplies: {
            let call = counter.increment()
            return [
                AgentReplyEvent(
                    timestamp: "2026-04-10T12:00:0\(call)Z",
                    phase: .commentary,
                    message: "reply-\(call)"
                )
            ]
        },
        fileExists: { _ in true },
        wait: waitStrategy.wait
    )

    await monitor.start { update in
        events.append("enter-\(update.replies[0].message)")

        if update.replies[0].message == "reply-1" {
            await firstEntered.open()
            await releaseFirst.wait()
        }

        events.append("exit-\(update.replies[0].message)")
    }

    await firstEntered.wait()
    waitStrategy.resumeNextWait()

    for _ in 0..<20 {
        await Task.yield()
    }

    #expect(events.snapshot() == ["enter-reply-1"])

    await releaseFirst.open()
    for _ in 0..<20 {
        await Task.yield()
    }
    await monitor.stop()
}

@Test
func stopThenImmediateStartDoesNotOverlapPreviousRun() async throws {
    let firstEntered = AsyncGate()
    let releaseFirst = AsyncGate()
    let secondEntered = AsyncGate()
    let waitStrategy = TestWaitStrategy()
    let pollCount = Counter()
    let events = SynchronizedBuffer<String>()

    let monitor = SessionReplyMonitor(
        sessionRootDirectory: URL(fileURLWithPath: "/tmp/codex-sessions", isDirectory: true),
        prime: {},
        pollReplies: {
            let call = pollCount.increment()
            return [
                AgentReplyEvent(
                    timestamp: "2026-04-10T12:00:0\(call)Z",
                    phase: .commentary,
                    message: "reply-\(call)"
                )
            ]
        },
        fileExists: { _ in true },
        wait: waitStrategy.wait
    )

    await monitor.start { update in
        let message = update.replies[0].message
        events.append("enter-\(message)")

        if message == "reply-1" {
            await firstEntered.open()
            await releaseFirst.wait()
        } else if message == "reply-2" {
            await secondEntered.open()
        }

        events.append("exit-\(message)")
    }

    await firstEntered.wait()
    await monitor.stop()

    await monitor.start { update in
        let message = update.replies[0].message
        events.append("restart-enter-\(message)")

        if message == "reply-2" {
            await secondEntered.open()
        }

        events.append("restart-exit-\(message)")
    }

    for _ in 0..<20 {
        await Task.yield()
    }

    #expect(events.snapshot() == ["enter-reply-1"])

    await releaseFirst.open()
    await secondEntered.wait()

    for _ in 0..<20 {
        await Task.yield()
    }

    let snapshot = events.snapshot()
    #expect(snapshot.starts(with: ["enter-reply-1", "exit-reply-1", "restart-enter-reply-2"]))
    #expect(!snapshot.contains("restart-enter-reply-1"))

    await monitor.stop()
}

@Test
func stopCancelsFurtherPollingWithoutNeedingRealSleep() async throws {
    let recorder = MonitorUpdateRecorder()
    let waitStrategy = TestWaitStrategy()
    let pollCount = Counter()

    let monitor = SessionReplyMonitor(
        sessionRootDirectory: URL(fileURLWithPath: "/tmp/codex-sessions", isDirectory: true),
        prime: {},
        pollReplies: {
            let call = pollCount.increment()
            return [
                AgentReplyEvent(
                    timestamp: "2026-04-10T12:00:0\(call)Z",
                    phase: .commentary,
                    message: "reply-\(call)"
                )
            ]
        },
        fileExists: { _ in true },
        wait: waitStrategy.wait
    )

    await monitor.start { update in
        await recorder.record(update)
    }

    let firstUpdate = await recorder.nextUpdate()
    #expect(firstUpdate.replies.map(\.message) == ["reply-1"])
    #expect(waitStrategy.waitCallCount == 1)

    await monitor.stop()
    waitStrategy.resumeNextWait()
    for _ in 0..<10 {
        await Task.yield()
    }

    #expect(pollCount.value == 1)
    #expect(await recorder.count == 1)
}

@Test
func pollerInitializerPrimesAndPollsThroughSessionDirectoryPoller() async throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let dayDirectory = root
        .appendingPathComponent("2026", isDirectory: true)
        .appendingPathComponent("04", isDirectory: true)
        .appendingPathComponent("10", isDirectory: true)
    try FileManager.default.createDirectory(at: dayDirectory, withIntermediateDirectories: true)

    let transcriptURL = dayDirectory.appendingPathComponent("rollout-1.jsonl")
    try """
    {"timestamp":"2026-04-10T12:00:00.000Z","type":"session_meta","payload":{"id":"session-123","timestamp":"2026-04-10T12:00:00.000Z","cwd":"/tmp/codex-notify-fixture"}}
    """.write(to: transcriptURL, atomically: true, encoding: .utf8)

    let recorder = MonitorUpdateRecorder()
    let waitStrategy = TestWaitStrategy()
    let monitor = SessionReplyMonitor(
        sessionRootDirectory: root,
        poller: {
            SessionDirectoryPoller(
                rootDirectory: root,
                sessionIndexResolver: SessionIndexResolver(indexURL: root.appendingPathComponent("session_index.jsonl")),
                now: { ISO8601DateFormatter().date(from: "2026-04-10T12:00:00Z")! }
            )
        },
        wait: waitStrategy.wait
    )

    await monitor.start { update in
        await recorder.record(update)
    }

    let firstUpdate = await recorder.nextUpdate()
    #expect(firstUpdate.status == .watchingNormally)
    #expect(firstUpdate.replies.isEmpty)

    try appendLine(
        """
        {"timestamp":"2026-04-10T12:00:01.000Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"new reply"}],"phase":"final_answer"}}
        """,
        to: transcriptURL
    )

    waitStrategy.resumeNextWait()

    await recorder.waitForCount(2)
    let updates = await recorder.snapshot()
    #expect(updates[1].status == .watchingNormally)
    #expect(updates[1].replies.map(\.message) == ["new reply"])

    await monitor.stop()
}

private func appendLine(_ line: String, to url: URL) throws {
    let handle = try FileHandle(forWritingTo: url)
    defer {
        try? handle.close()
    }

    try handle.seekToEnd()
    try handle.write(contentsOf: Data((line + "\n").utf8))
}

private actor MonitorUpdateRecorder {
    private var updates: [SessionReplyMonitor.Update] = []
    private var nextContinuation: CheckedContinuation<SessionReplyMonitor.Update, Never>?
    private var countContinuations: [(target: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func record(_ update: SessionReplyMonitor.Update) {
        updates.append(update)
        nextContinuation?.resume(returning: update)
        nextContinuation = nil

        let ready = countContinuations.filter { updates.count >= $0.target }
        countContinuations.removeAll { updates.count >= $0.target }
        ready.forEach { $0.continuation.resume() }
    }

    func nextUpdate() async -> SessionReplyMonitor.Update {
        if let update = updates.last {
            return update
        }

        return await withCheckedContinuation { continuation in
            nextContinuation = continuation
        }
    }

    func waitForCount(_ target: Int) async {
        guard updates.count < target else {
            return
        }

        await withCheckedContinuation { continuation in
            countContinuations.append((target, continuation))
        }
    }

    func snapshot() -> [SessionReplyMonitor.Update] {
        updates
    }

    var count: Int {
        updates.count
    }
}

private final class TestWaitStrategy: @unchecked Sendable {
    private let lock = NSLock()
    private var waitContinuations: [CheckedContinuation<Void, Error>] = []
    private var storage = 0

    func wait(_: Duration) async throws {
        incrementWaitCount()

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                append(continuation)
            }
        } onCancel: {
            self.cancelAll()
        }
    }

    var waitCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func resumeNextWait() {
        lock.lock()
        let continuation = waitContinuations.isEmpty ? nil : waitContinuations.removeFirst()
        lock.unlock()
        continuation?.resume()
    }

    private func incrementWaitCount() {
        lock.lock()
        defer { lock.unlock() }
        storage += 1
    }

    private func append(_ continuation: CheckedContinuation<Void, Error>) {
        lock.lock()
        defer { lock.unlock() }
        waitContinuations.append(continuation)
    }

    private func cancelAll() {
        lock.lock()
        let continuations = waitContinuations
        waitContinuations.removeAll()
        lock.unlock()
        continuations.forEach { $0.resume(throwing: CancellationError()) }
    }
}

private actor AsyncGate {
    private var isOpen = false
    private var continuations: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else {
            return
        }

        await withCheckedContinuation { continuation in
            continuations.append(continuation)
        }
    }

    func open() {
        isOpen = true
        let pending = continuations
        continuations.removeAll()
        pending.forEach { $0.resume() }
    }
}

private actor AsyncFlag {
    private var storage = false

    func markSet() {
        storage = true
    }

    var isSet: Bool {
        storage
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0

    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        storage += 1
        return storage
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

private final class SynchronizedBuffer<Element: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var elements: [Element] = []

    func append(_ element: Element) {
        lock.lock()
        defer { lock.unlock() }
        elements.append(element)
    }

    func snapshot() -> [Element] {
        lock.lock()
        defer { lock.unlock() }
        return elements
    }
}

private enum Failure: Error {
    case expected
}
