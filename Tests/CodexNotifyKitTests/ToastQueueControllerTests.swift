import Foundation
import Testing
@testable import CodexNotifyKit

@MainActor
private final class TestToastPresenter: ToastPresenting {
    enum Failure: Error {
        case failed
    }

    private(set) var presentedPayloads: [ToastPayload] = []
    private(set) var dismissCallCount = 0
    var failingPayloadIDs: Set<String> = []
    private var clickHandlers: [String: () -> Void] = [:]

    func present(_ payload: ToastPayload, onClick: @escaping () -> Void) throws {
        if failingPayloadIDs.contains(payload.id) {
            throw Failure.failed
        }

        presentedPayloads.append(payload)
        clickHandlers[payload.id] = onClick
    }

    func dismiss(completion: @escaping () -> Void) {
        dismissCallCount += 1
        completion()
    }

    func click(payloadID: String) {
        clickHandlers[payloadID]?()
    }
}

private final class TestScheduledTask: ToastScheduledTask {
    private(set) var isCancelled = false

    func cancel() {
        isCancelled = true
    }
}

@MainActor
private final class TestToastTimerScheduler: ToastTimerScheduling {
    struct ScheduledEntry {
        let interval: TimeInterval
        let task: TestScheduledTask
        let block: () -> Void
    }

    private(set) var entries: [ScheduledEntry] = []

    @discardableResult
    func schedule(after interval: TimeInterval, _ block: @escaping () -> Void) -> ToastScheduledTask {
        let task = TestScheduledTask()
        entries.append(ScheduledEntry(interval: interval, task: task, block: block))
        return task
    }

    func fireFirstActiveEntry() {
        let entry = entries.removeFirst()
        if !entry.task.isCancelled {
            entry.block()
        }
    }
}

@MainActor
private func makePayload(idSuffix: String) -> ToastPayload {
    ToastPayload(
        reply: AgentReplyEvent(
            timestamp: "2026-04-09T10:00:0\(idSuffix)Z",
            phase: .commentary,
            message: "Reply \(idSuffix)",
            threadTitle: "Thread \(idSuffix)"
        )
    )
}

@Test
@MainActor
func enqueuingFirstPayloadPresentsImmediately() {
    let presenter = TestToastPresenter()
    let scheduler = TestToastTimerScheduler()
    let queue = ToastQueueController(
        presenter: presenter,
        timerScheduler: scheduler,
        displayDuration: 4,
        onActivate: { _ in }
    )

    let payload = makePayload(idSuffix: "1")
    queue.enqueue(payload)

    #expect(presenter.presentedPayloads == [payload])
    #expect(scheduler.entries.count == 1)
    #expect(scheduler.entries.first?.interval == 4)
}

@Test
@MainActor
func enqueuingWhileVisibleWaitsForTimeoutBeforeShowingNext() {
    let presenter = TestToastPresenter()
    let scheduler = TestToastTimerScheduler()
    let queue = ToastQueueController(
        presenter: presenter,
        timerScheduler: scheduler,
        displayDuration: 4,
        onActivate: { _ in }
    )

    let first = makePayload(idSuffix: "1")
    let second = makePayload(idSuffix: "2")

    queue.enqueue(first)
    queue.enqueue(second)

    #expect(presenter.presentedPayloads == [first])

    scheduler.fireFirstActiveEntry()

    #expect(presenter.dismissCallCount == 1)
    #expect(presenter.presentedPayloads == [first, second])
}

@Test
@MainActor
func clickingCurrentToastActivatesAndAdvancesQueue() {
    let presenter = TestToastPresenter()
    let scheduler = TestToastTimerScheduler()
    var activated: [ToastPayload] = []
    let queue = ToastQueueController(
        presenter: presenter,
        timerScheduler: scheduler,
        displayDuration: 4,
        onActivate: { activated.append($0) }
    )

    let first = makePayload(idSuffix: "1")
    let second = makePayload(idSuffix: "2")

    queue.enqueue(first)
    queue.enqueue(second)

    let activeTask = try! #require(scheduler.entries.first?.task)
    presenter.click(payloadID: first.id)

    #expect(activeTask.isCancelled)
    #expect(activated == [first])
    #expect(presenter.dismissCallCount == 1)
    #expect(presenter.presentedPayloads == [first, second])
}

@Test
@MainActor
func timeoutDismissalAdvancesQueue() {
    let presenter = TestToastPresenter()
    let scheduler = TestToastTimerScheduler()
    let queue = ToastQueueController(
        presenter: presenter,
        timerScheduler: scheduler,
        displayDuration: 4,
        onActivate: { _ in }
    )

    let first = makePayload(idSuffix: "1")
    let second = makePayload(idSuffix: "2")

    queue.enqueue(first)
    queue.enqueue(second)
    scheduler.fireFirstActiveEntry()

    #expect(presenter.dismissCallCount == 1)
    #expect(presenter.presentedPayloads == [first, second])
    #expect(scheduler.entries.count == 1)
}

@Test
@MainActor
func presenterFailureLogsAndContinuesToLaterItems() {
    let presenter = TestToastPresenter()
    let scheduler = TestToastTimerScheduler()
    var loggedErrors: [String] = []
    let queue = ToastQueueController(
        presenter: presenter,
        timerScheduler: scheduler,
        displayDuration: 4,
        onActivate: { _ in },
        onError: { loggedErrors.append($0) }
    )

    let failing = makePayload(idSuffix: "1")
    let succeeding = makePayload(idSuffix: "2")
    presenter.failingPayloadIDs = [failing.id]

    queue.enqueue(failing)
    queue.enqueue(succeeding)

    #expect(loggedErrors.count == 1)
    #expect(presenter.presentedPayloads == [succeeding])
    #expect(scheduler.entries.count == 1)
}

@Test
@MainActor
func clearingQueueCancelsVisibleToastAndDropsQueuedPayloads() {
    let presenter = TestToastPresenter()
    let scheduler = TestToastTimerScheduler()
    let queue = ToastQueueController(
        presenter: presenter,
        timerScheduler: scheduler,
        displayDuration: 4,
        onActivate: { _ in }
    )

    let first = makePayload(idSuffix: "1")
    let second = makePayload(idSuffix: "2")

    queue.enqueue(first)
    queue.enqueue(second)

    let activeTask = try! #require(scheduler.entries.first?.task)

    queue.clear()
    scheduler.fireFirstActiveEntry()

    #expect(activeTask.isCancelled)
    #expect(presenter.dismissCallCount == 1)
    #expect(presenter.presentedPayloads == [first])
}
