import AppKit
import CodexNotifyKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private enum RuntimeStatus: Equatable {
        case watchingNormally
        case pollingError(String)
        case sessionFolderMissing

        var title: String {
            switch self {
            case .watchingNormally:
                return "Watching normally"
            case .pollingError:
                return "Polling error"
            case .sessionFolderMissing:
                return "Codex session folder missing"
            }
        }

        var detail: String? {
            switch self {
            case .watchingNormally:
                return nil
            case .pollingError(let message):
                return message
            case .sessionFolderMissing:
                return "Waiting for ~/.codex/sessions to appear."
            }
        }
    }

    private final class ReplyActionContext: NSObject {
        let reply: AgentReplyEvent

        init(reply: AgentReplyEvent) {
            self.reply = reply
        }
    }

    private let codexBundleIdentifier = "com.openai.codex"
    private let pollInterval: TimeInterval = 0.25
    private let sessionRootDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".codex/sessions", isDirectory: true)

    private lazy var poller = SessionDirectoryPoller(rootDirectory: sessionRootDirectory)
    private let settingsStore = SettingsStore()
    private let launchAgentManager = LaunchAgentManager()
    private let recentReplyStore = RecentReplyStore(capacity: 10)
    private let toastPresenter = ToastPanelController()
    private let toastTimerScheduler = FoundationToastTimerScheduler()

    private lazy var toastQueue = ToastQueueController(
        presenter: toastPresenter,
        timerScheduler: toastTimerScheduler,
        displayDuration: 4,
        onActivate: { [weak self] payload in
            self?.openCodexForToast(payload)
        },
        onError: { message in
            NSLog("CodexNotify toast presentation failed: \(message)")
        }
    )

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var timer: Timer?
    private var unreadCount = 0
    private var lastPollingError: String?
    private var runtimeStatus: RuntimeStatus = .watchingNormally

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMenu()
        configureWorkspaceObserver()
        repairLaunchAtLoginIfNeeded()
        updateRuntimeStatus()
        refreshStatusItem()

        do {
            try poller.prime()
            lastPollingError = nil
        } catch {
            lastPollingError = error.localizedDescription
            NSLog("CodexNotify prime failed: \(error.localizedDescription)")
        }
        updateRuntimeStatus()

        let timer = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollForReplies()
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
    }

    @objc
    private func toggleLaunchAtLogin(_ sender: Any?) {
        let updatedValue = !settingsStore.launchAtLoginEnabled

        do {
            try launchAgentManager.sync(
                isEnabled: updatedValue,
                executablePath: currentExecutablePath
            )
            settingsStore.launchAtLoginEnabled = updatedValue
        } catch {
            NSLog("CodexNotify launch-at-login update failed: \(error.localizedDescription)")
        }

        rebuildMenu()
    }

    @objc
    private func openCodex(_ sender: Any?) {
        do {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open", isDirectory: false)
            process.arguments = ["-b", codexBundleIdentifier]
            clearUnread(nil)
            try process.run()
        } catch {
            NSLog("CodexNotify failed to open Codex: \(error.localizedDescription)")
        }
    }

    @objc
    private func openCodexForReply(_ sender: Any?) {
        guard reply(from: sender) != nil else {
            openCodex(sender)
            return
        }

        openCodex(sender)
    }

    @objc
    private func copyThreadTitleForReply(_ sender: Any?) {
        guard let reply = reply(from: sender) else {
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(NotificationFormatter.title(for: reply), forType: .string)
    }

    @objc
    private func revealTranscriptForReply(_ sender: Any?) {
        guard
            let reply = reply(from: sender),
            let transcriptURL = reply.transcriptURL
        else {
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting([transcriptURL])
    }

    @objc
    private func clearUnread(_ sender: Any?) {
        unreadCount = 0
        refreshStatusItem()
    }

    @objc
    private func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    @objc
    private func didActivateApplication(_ notification: Notification) {
        if isCodexFrontmost {
            clearUnread(nil)
        }
    }

    private func pollForReplies() {
        if isCodexFrontmost, unreadCount > 0 {
            clearUnread(nil)
        }

        guard FileManager.default.fileExists(atPath: sessionRootDirectory.path) else {
            lastPollingError = nil
            updateRuntimeStatus()
            return
        }

        do {
            let replies = try poller.poll()
            lastPollingError = nil
            updateRuntimeStatus()

            if !replies.isEmpty {
                replies.forEach(recentReplyStore.record)
                rebuildMenu()
            }

            guard !isCodexFrontmost, !replies.isEmpty else {
                return
            }

            unreadCount += replies.count
            refreshStatusItem()
            enqueueToasts(for: replies)
        } catch {
            lastPollingError = error.localizedDescription
            updateRuntimeStatus()
            NSLog("CodexNotify poll failed: \(error.localizedDescription)")
        }
    }

    private func configureMenu() {
        statusItem.menu = menu
        rebuildMenu()
    }

    private func configureWorkspaceObserver() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(didActivateApplication(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
    }

    private func enqueueToasts(for replies: [AgentReplyEvent]) {
        for reply in replies {
            toastQueue.enqueue(ToastPayload(reply: reply))
        }
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        menu.addItem(toggleMenuItem(
            title: "Launch at Login",
            isOn: settingsStore.launchAtLoginEnabled,
            action: #selector(toggleLaunchAtLogin(_:))
        ))
        menu.addItem(.separator())

        let statusItem = NSMenuItem(title: runtimeStatus.title, action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        menu.addItem(statusItem)

        if let detail = runtimeStatus.detail {
            let detailItem = NSMenuItem(title: detail, action: nil, keyEquivalent: "")
            detailItem.isEnabled = false
            menu.addItem(detailItem)
        }

        menu.addItem(.separator())

        let recentRepliesHeader = NSMenuItem(title: "Recent Replies", action: nil, keyEquivalent: "")
        recentRepliesHeader.isEnabled = false
        menu.addItem(recentRepliesHeader)

        if recentReplyStore.items.isEmpty {
            let emptyItem = NSMenuItem(title: "No recent replies", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            recentReplyStore.items.forEach { reply in
                menu.addItem(recentReplyMenuItem(for: reply))
            }
        }

        menu.addItem(.separator())
        menu.addItem(actionMenuItem(title: "Open Codex", action: #selector(openCodex(_:)), keyEquivalent: "o"))
        menu.addItem(actionMenuItem(title: "Clear Indicator", action: #selector(clearUnread(_:)), keyEquivalent: "c"))
        menu.addItem(.separator())
        menu.addItem(actionMenuItem(title: "Quit Codex Notify", action: #selector(quit(_:)), keyEquivalent: "q"))
    }

    private func toggleMenuItem(title: String, isOn: Bool, action: Selector) -> NSMenuItem {
        let item = actionMenuItem(title: title, action: action)
        item.state = isOn ? .on : .off
        return item
    }

    private func actionMenuItem(title: String, action: Selector, keyEquivalent: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        return item
    }

    private func recentReplyMenuItem(for reply: AgentReplyEvent) -> NSMenuItem {
        let item = NSMenuItem(title: NotificationFormatter.recentReplyTitle(for: reply), action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: item.title)

        let snippetItem = NSMenuItem(
            title: NotificationFormatter.body(for: reply, limit: 80),
            action: nil,
            keyEquivalent: ""
        )
        snippetItem.isEnabled = false
        submenu.addItem(snippetItem)
        submenu.addItem(.separator())

        let context = ReplyActionContext(reply: reply)

        let openItem = actionMenuItem(title: "Open Codex", action: #selector(openCodexForReply(_:)))
        openItem.representedObject = context
        submenu.addItem(openItem)

        let copyItem = actionMenuItem(title: "Copy Thread Title", action: #selector(copyThreadTitleForReply(_:)))
        copyItem.representedObject = context
        submenu.addItem(copyItem)

        let revealItem = actionMenuItem(title: "Reveal Transcript in Finder", action: #selector(revealTranscriptForReply(_:)))
        revealItem.representedObject = context
        revealItem.isEnabled = reply.transcriptURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        submenu.addItem(revealItem)

        item.submenu = submenu
        return item
    }

    private func refreshStatusItem() {
        guard let button = statusItem.button else {
            return
        }

        let hasUnread = unreadCount > 0
        let symbolName = hasUnread ? "bell.badge.fill" : "bell"
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Codex Notify")
        image?.isTemplate = !hasUnread
        button.image = image
        button.title = image == nil ? (hasUnread ? "!" : "CN") : ""
        button.contentTintColor = hasUnread ? .systemRed : nil
        button.toolTip = hasUnread ? "Codex replies waiting: \(unreadCount)" : "Codex Notify"
    }

    private func updateRuntimeStatus() {
        let nextStatus: RuntimeStatus

        if !FileManager.default.fileExists(atPath: sessionRootDirectory.path) {
            nextStatus = .sessionFolderMissing
        } else if let lastPollingError {
            nextStatus = .pollingError(lastPollingError)
        } else {
            nextStatus = .watchingNormally
        }

        guard nextStatus != runtimeStatus else {
            return
        }

        runtimeStatus = nextStatus
        rebuildMenu()
    }

    private func openCodexForToast(_ payload: ToastPayload) {
        _ = payload
        openCodex(nil)
    }

    private func reply(from sender: Any?) -> AgentReplyEvent? {
        ((sender as? NSMenuItem)
            .flatMap { $0.representedObject as? ReplyActionContext })?
            .reply
    }

    private var isCodexFrontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == codexBundleIdentifier
    }

    private var currentExecutablePath: String {
        Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
    }

    private func repairLaunchAtLoginIfNeeded() {
        guard settingsStore.launchAtLoginEnabled else {
            return
        }

        do {
            try launchAgentManager.sync(
                isEnabled: true,
                executablePath: currentExecutablePath
            )
        } catch {
            NSLog("CodexNotify launch-at-login repair failed: \(error.localizedDescription)")
        }
    }
}
