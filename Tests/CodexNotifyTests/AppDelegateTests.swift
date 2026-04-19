import AppKit
import Foundation
import Testing
@testable import CodexNotify
@testable import CodexNotifyKit

@MainActor
struct AppDelegateTests {
    @Test
    func applicationLifecycleStartsAndStopsReplyMonitor() async {
        let environment = TestSettingsEnvironment()
        defer { environment.cleanup() }
        _ = NSApplication.shared
        let replyMonitor = ReplyMonitorSpy()
        let delegate = AppDelegate(
            replyMonitor: replyMonitor,
            settingsStore: environment.settingsStore,
            recentReplyStore: RecentReplyStore(capacity: 10),
            enqueueToast: { _ in },
            isCodexFrontmost: { false }
        )

        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        await replyMonitor.waitForStart()

        delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        await replyMonitor.waitForStop()

        let counts = await replyMonitor.counts()
        #expect(counts.start == 1)
        #expect(counts.stop == 1)
    }

    @Test
    func privacyModeFiltersCommentaryRepliesAndAvoidsRecentReplyRetention() throws {
        let environment = TestSettingsEnvironment()
        defer { environment.cleanup() }
        environment.settingsStore.privacyModeEnabled = true

        var payloads: [ToastPayload] = []
        let delegate = AppDelegate(
            settingsStore: environment.settingsStore,
            recentReplyStore: RecentReplyStore(capacity: 10),
            enqueueToast: { payload in
                payloads.append(payload)
            },
            isCodexFrontmost: { false }
        )
        delegate.prepareForTesting()

        delegate.handleMonitorUpdate(
            SessionReplyMonitor.Update(
                status: .watchingNormally,
                replies: [
                    AgentReplyEvent(
                        timestamp: "2026-04-18T10:00:00Z",
                        phase: .commentary,
                        message: "internal progress",
                        threadTitle: "Private Thread"
                    ),
                    AgentReplyEvent(
                        timestamp: "2026-04-18T10:00:01Z",
                        phase: .finalAnswer,
                        message: "sensitive answer",
                        threadTitle: "Private Thread"
                    ),
                ]
            )
        )

        #expect(delegate.recentRepliesForTesting.isEmpty)
        #expect(delegate.unreadCountForTesting == 1)
        #expect(delegate.menuItemTitlesForTesting.contains("Recent replies hidden while Privacy Mode is on"))

        let payload = try #require(payloads.onlyElement)
        #expect(payload.title == "Private Thread")
        #expect(payload.phaseLabel == nil)
        #expect(payload.snippet == "")
    }

    @Test
    func enablingPrivacyModeClearsVisibleAndQueuedToastsImmediately() throws {
        let environment = TestSettingsEnvironment()
        defer { environment.cleanup() }
        let presenter = TestToastPresenter()
        let scheduler = TestToastTimerScheduler()
        let delegate = AppDelegate(
            settingsStore: environment.settingsStore,
            recentReplyStore: RecentReplyStore(capacity: 10),
            toastPresenter: presenter,
            toastTimerScheduler: scheduler,
            isCodexFrontmost: { false }
        )
        delegate.prepareForTesting()

        delegate.handleMonitorUpdate(
            SessionReplyMonitor.Update(
                status: .watchingNormally,
                replies: [
                    AgentReplyEvent(
                        timestamp: "2026-04-18T10:00:00Z",
                        phase: .finalAnswer,
                        message: "visible answer",
                        threadTitle: "Visible Thread"
                    ),
                    AgentReplyEvent(
                        timestamp: "2026-04-18T10:00:01Z",
                        phase: .finalAnswer,
                        message: "queued answer",
                        threadTitle: "Visible Thread"
                    ),
                ]
            )
        )

        let activeTask = try #require(scheduler.entries.first?.task)

        delegate.setPrivacyModeEnabled(true)
        scheduler.fireFirstActiveEntry()

        #expect(activeTask.isCancelled)
        #expect(presenter.dismissCallCount == 1)
        #expect(presenter.presentedPayloads.count == 1)
        #expect(delegate.recentRepliesForTesting.isEmpty)
    }

    @Test
    func enablingPrivacyModeClearsExistingRecentRepliesImmediately() throws {
        let environment = TestSettingsEnvironment()
        defer { environment.cleanup() }
        var payloads: [ToastPayload] = []
        let delegate = AppDelegate(
            settingsStore: environment.settingsStore,
            recentReplyStore: RecentReplyStore(capacity: 10),
            enqueueToast: { payload in
                payloads.append(payload)
            },
            isCodexFrontmost: { false }
        )
        delegate.prepareForTesting()

        delegate.handleMonitorUpdate(
            SessionReplyMonitor.Update(
                status: .watchingNormally,
                replies: [
                    AgentReplyEvent(
                        timestamp: "2026-04-18T10:00:00Z",
                        phase: .finalAnswer,
                        message: "visible answer",
                        threadTitle: "Visible Thread"
                    )
                ]
            )
        )

        #expect(delegate.recentRepliesForTesting.count == 1)

        delegate.setPrivacyModeEnabled(true)

        #expect(delegate.recentRepliesForTesting.isEmpty)
        #expect(delegate.menuItemTitlesForTesting.contains("Recent replies hidden while Privacy Mode is on"))
        #expect(payloads.count == 1)
    }

    @Test
    func monitorStatusesMapIntoRuntimeStatusMenuState() {
        let environment = TestSettingsEnvironment()
        defer { environment.cleanup() }
        let sessionRootDirectory = URL(fileURLWithPath: "/Volumes/Data/custom-codex-home/sessions", isDirectory: true)
        let delegate = AppDelegate(
            sessionRootDirectory: sessionRootDirectory,
            settingsStore: environment.settingsStore,
            recentReplyStore: RecentReplyStore(capacity: 10),
            enqueueToast: { _ in },
            isCodexFrontmost: { false }
        )
        delegate.prepareForTesting()

        delegate.handleMonitorUpdate(.init(status: .pollingError("boom"), replies: []))
        #expect(delegate.runtimeStatusTitleForTesting == "Polling error")
        #expect(delegate.menuItemTitlesForTesting.contains("boom"))

        delegate.handleMonitorUpdate(.init(status: .sessionFolderMissing, replies: []))
        #expect(delegate.runtimeStatusTitleForTesting == "Codex session folder missing")
        #expect(delegate.menuItemTitlesForTesting.contains("Waiting for /Volumes/Data/custom-codex-home/sessions to appear."))

        delegate.handleMonitorUpdate(.init(status: .watchingNormally, replies: []))
        #expect(delegate.runtimeStatusTitleForTesting == "Watching normally")
        #expect(!delegate.menuItemTitlesForTesting.contains("boom"))
    }

}

private extension Array {
    var onlyElement: Element? {
        count == 1 ? first : nil
    }
}

@MainActor
private final class TestToastPresenter: ToastPresenting {
    private(set) var presentedPayloads: [ToastPayload] = []
    private(set) var dismissCallCount = 0

    func present(_ payload: ToastPayload, onClick: @escaping () -> Void) throws {
        presentedPayloads.append(payload)
    }

    func dismiss(completion: @escaping () -> Void) {
        dismissCallCount += 1
        completion()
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
        let task: TestScheduledTask
        let block: () -> Void
    }

    private(set) var entries: [ScheduledEntry] = []

    @discardableResult
    func schedule(after interval: TimeInterval, _ block: @escaping () -> Void) -> ToastScheduledTask {
        let task = TestScheduledTask()
        entries.append(ScheduledEntry(task: task, block: block))
        return task
    }

    func fireFirstActiveEntry() {
        let entry = entries.removeFirst()
        if !entry.task.isCancelled {
            entry.block()
        }
    }
}

actor ReplyMonitorSpy: ReplyMonitoring {
    private var startCount = 0
    private var stopCount = 0
    private var startContinuation: CheckedContinuation<Void, Never>?
    private var stopContinuation: CheckedContinuation<Void, Never>?

    func start(onUpdate: @escaping SessionReplyMonitor.UpdateHandler) async {
        _ = onUpdate
        startCount += 1
        startContinuation?.resume()
        startContinuation = nil
    }

    func stop() async {
        stopCount += 1
        stopContinuation?.resume()
        stopContinuation = nil
    }

    func waitForStart() async {
        guard startCount == 0 else {
            return
        }

        await withCheckedContinuation { continuation in
            startContinuation = continuation
        }
    }

    func waitForStop() async {
        guard stopCount == 0 else {
            return
        }

        await withCheckedContinuation { continuation in
            stopContinuation = continuation
        }
    }

    func counts() -> (start: Int, stop: Int) {
        (startCount, stopCount)
    }
}

private struct TestSettingsEnvironment {
    let suiteName = "CodexNotify.AppDelegateTests.\(UUID().uuidString)"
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
