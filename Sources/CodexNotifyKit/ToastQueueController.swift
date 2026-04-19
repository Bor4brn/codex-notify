import Foundation

public protocol ToastScheduledTask: AnyObject {
    func cancel()
}

@MainActor
public protocol ToastTimerScheduling {
    @discardableResult
    func schedule(after interval: TimeInterval, _ block: @escaping () -> Void) -> ToastScheduledTask
}

@MainActor
public protocol ToastPresenting: AnyObject {
    func present(_ payload: ToastPayload, onClick: @escaping () -> Void) throws
    func dismiss(completion: @escaping () -> Void)
}

@MainActor
public final class FoundationToastTimerScheduler: ToastTimerScheduling {
    public init() {}

    @discardableResult
    public func schedule(after interval: TimeInterval, _ block: @escaping () -> Void) -> ToastScheduledTask {
        let actionTarget = FoundationToastTimerActionTarget(block: block)
        let timer = Timer(
            timeInterval: interval,
            target: actionTarget,
            selector: #selector(FoundationToastTimerActionTarget.fire),
            userInfo: nil,
            repeats: false
        )
        RunLoop.main.add(timer, forMode: .common)
        return FoundationToastScheduledTask(timer: timer, actionTarget: actionTarget)
    }
}

private final class FoundationToastTimerActionTarget: NSObject {
    private let block: () -> Void

    init(block: @escaping () -> Void) {
        self.block = block
    }

    @objc
    func fire() {
        block()
    }
}

private final class FoundationToastScheduledTask: ToastScheduledTask {
    private let timer: Timer
    private let actionTarget: FoundationToastTimerActionTarget

    init(timer: Timer, actionTarget: FoundationToastTimerActionTarget) {
        self.timer = timer
        self.actionTarget = actionTarget
    }

    func cancel() {
        _ = actionTarget
        timer.invalidate()
    }
}

@MainActor
public final class ToastQueueController {
    private let presenter: any ToastPresenting
    private let timerScheduler: any ToastTimerScheduling
    private let displayDuration: TimeInterval
    private let onActivate: (ToastPayload) -> Void
    private let onError: (String) -> Void

    private var queuedPayloads: [ToastPayload] = []
    private var activePayload: ToastPayload?
    private var activeDismissTask: ToastScheduledTask?
    private var isDismissing = false

    public init(
        presenter: any ToastPresenting,
        timerScheduler: any ToastTimerScheduling,
        displayDuration: TimeInterval = 4,
        onActivate: @escaping (ToastPayload) -> Void,
        onError: @escaping (String) -> Void = { _ in }
    ) {
        self.presenter = presenter
        self.timerScheduler = timerScheduler
        self.displayDuration = displayDuration
        self.onActivate = onActivate
        self.onError = onError
    }

    public func enqueue(_ payload: ToastPayload) {
        queuedPayloads.append(payload)
        presentNextIfPossible()
    }

    public func clear() {
        queuedPayloads.removeAll()
        activeDismissTask?.cancel()
        activeDismissTask = nil

        guard activePayload != nil, !isDismissing else {
            return
        }

        isDismissing = true
        presenter.dismiss { [weak self] in
            self?.finishDismissal()
        }
    }

    private func presentNextIfPossible() {
        guard activePayload == nil, !isDismissing, !queuedPayloads.isEmpty else {
            return
        }

        let payload = queuedPayloads.removeFirst()

        do {
            try presenter.present(payload, onClick: { [weak self] in
                self?.handleClick(for: payload.id)
            })
            activePayload = payload
            activeDismissTask = timerScheduler.schedule(after: displayDuration) { [weak self] in
                self?.handleTimeout(for: payload.id)
            }
        } catch {
            onError("Toast presentation failed: \(error.localizedDescription)")
            presentNextIfPossible()
        }
    }

    private func handleClick(for payloadID: String) {
        guard let activePayload, activePayload.id == payloadID else {
            return
        }

        onActivate(activePayload)
        dismissActiveToast()
    }

    private func handleTimeout(for payloadID: String) {
        guard let activePayload, activePayload.id == payloadID else {
            return
        }

        dismissActiveToast()
    }

    private func dismissActiveToast() {
        guard activePayload != nil, !isDismissing else {
            return
        }

        activeDismissTask?.cancel()
        activeDismissTask = nil
        isDismissing = true

        presenter.dismiss { [weak self] in
            self?.finishDismissal()
        }
    }

    private func finishDismissal() {
        activePayload = nil
        isDismissing = false
        presentNextIfPossible()
    }
}
