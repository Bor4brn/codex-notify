import AppKit
import CodexNotifyKit

protocol ReplyMonitoring: Sendable {
    func start(onUpdate: @escaping SessionReplyMonitor.UpdateHandler) async
    func stop() async
}

extension SessionReplyMonitor: ReplyMonitoring {}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    enum RuntimeStatus: Equatable {
        case watchingNormally
        case pollingError(String)
        case sessionFolderMissing(String)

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
            case .sessionFolderMissing(let path):
                return "Waiting for \(path) to appear."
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
    private let sessionRootDirectory: URL
    private let replyMonitor: any ReplyMonitoring
    private let settingsStore: SettingsStore
    private let launchAgentManager: LaunchAgentManager
    private let recentReplyStore: RecentReplyStore
    private let toastPresenter: any ToastPresenting
    private let toastTimerScheduler: any ToastTimerScheduling
    private let enqueueToastOverride: ((ToastPayload) -> Void)?
    private let codexFrontmostProvider: () -> Bool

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
    private var unreadCount = 0
    private var runtimeStatus: RuntimeStatus = .watchingNormally

    init(
        sessionRootDirectory: URL? = nil,
        replyMonitor: (any ReplyMonitoring)? = nil,
        settingsStore: SettingsStore = SettingsStore(),
        launchAgentManager: LaunchAgentManager = LaunchAgentManager(),
        recentReplyStore: RecentReplyStore = RecentReplyStore(capacity: 10),
        toastPresenter: any ToastPresenting = ToastPanelController(),
        toastTimerScheduler: any ToastTimerScheduling = FoundationToastTimerScheduler(),
        enqueueToast: ((ToastPayload) -> Void)? = nil,
        isCodexFrontmost: @escaping () -> Bool = {
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.openai.codex"
        }
    ) {
        let resolvedLocation: CodexDataLocation
        if let sessionRootDirectory {
            resolvedLocation = CodexDataLocation(sessionRootDirectory: sessionRootDirectory)
        } else {
            let resolved = CodexDataLocationResolver(settingsStore: settingsStore).resolve()
            resolvedLocation = resolved.location

            if resolved.source == .commandLineArgument || resolved.source == .environment {
                settingsStore.codexHomePath = resolved.location.codexHomeDirectory.path
            }
        }

        let resolvedSessionRootDirectory = sessionRootDirectory ?? resolvedLocation.sessionRootDirectory

        self.sessionRootDirectory = resolvedSessionRootDirectory
        self.replyMonitor = replyMonitor ?? SessionReplyMonitor(
            sessionRootDirectory: resolvedSessionRootDirectory,
            poller: {
                SessionDirectoryPoller(
                    rootDirectory: resolvedSessionRootDirectory,
                    sessionIndexResolver: SessionIndexResolver(indexURL: resolvedLocation.sessionIndexURL)
                )
            }
        )
        self.settingsStore = settingsStore
        self.launchAgentManager = launchAgentManager
        self.recentReplyStore = recentReplyStore
        self.toastPresenter = toastPresenter
        self.toastTimerScheduler = toastTimerScheduler
        self.enqueueToastOverride = enqueueToast
        self.codexFrontmostProvider = isCodexFrontmost
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMenu()
        configureWorkspaceObserver()
        repairLaunchAtLoginIfNeeded()
        refreshStatusItem()

        Task { [weak self] in
            guard let self else {
                return
            }

            await replyMonitor.start { [weak self] update in
                await MainActor.run {
                    self?.handleMonitorUpdate(update)
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Task {
            await replyMonitor.stop()
        }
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
        pasteboard.setString(
            NotificationFormatter.title(for: reply, privacyModeEnabled: settingsStore.privacyModeEnabled),
            forType: .string
        )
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
    private func togglePrivacyMode(_ sender: Any?) {
        setPrivacyModeEnabled(!settingsStore.privacyModeEnabled)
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
            let payload = ToastPayload(reply: reply, privacyModeEnabled: settingsStore.privacyModeEnabled)
            if let enqueueToastOverride {
                enqueueToastOverride(payload)
            } else {
                toastQueue.enqueue(payload)
            }
        }
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        menu.addItem(toggleMenuItem(
            title: "Launch at Login",
            isOn: settingsStore.launchAtLoginEnabled,
            action: #selector(toggleLaunchAtLogin(_:))
        ))
        menu.addItem(toggleMenuItem(
            title: "Privacy Mode",
            isOn: settingsStore.privacyModeEnabled,
            action: #selector(togglePrivacyMode(_:))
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

        if settingsStore.privacyModeEnabled {
            let hiddenItem = NSMenuItem(
                title: "Recent replies hidden while Privacy Mode is on",
                action: nil,
                keyEquivalent: ""
            )
            hiddenItem.isEnabled = false
            menu.addItem(hiddenItem)
        } else if recentReplyStore.items.isEmpty {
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
        let item = NSMenuItem(
            title: NotificationFormatter.recentReplyTitle(
                for: reply,
                privacyModeEnabled: settingsStore.privacyModeEnabled
            ),
            action: nil,
            keyEquivalent: ""
        )
        let submenu = NSMenu(title: item.title)

        let snippetItem = NSMenuItem(
            title: NotificationFormatter.body(
                for: reply,
                privacyModeEnabled: settingsStore.privacyModeEnabled,
                limit: 80
            ),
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
        codexFrontmostProvider()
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

    func prepareForTesting() {
        configureMenu()
    }

    func setPrivacyModeEnabled(_ isEnabled: Bool) {
        guard settingsStore.privacyModeEnabled != isEnabled else {
            return
        }

        settingsStore.privacyModeEnabled = isEnabled

        if isEnabled {
            recentReplyStore.clear()
            toastQueue.clear()
        }

        rebuildMenu()
    }

    func handleMonitorUpdate(_ update: SessionReplyMonitor.Update) {
        if isCodexFrontmost, unreadCount > 0 {
            clearUnread(nil)
        }

        applyRuntimeStatus(update.status)

        let visibleReplies = update.replies.filter {
            PrivacyMode.allowsReply($0.phase, isEnabled: settingsStore.privacyModeEnabled)
        }

        if !settingsStore.privacyModeEnabled, !visibleReplies.isEmpty {
            visibleReplies.forEach(recentReplyStore.record)
            rebuildMenu()
        }

        guard !isCodexFrontmost, !visibleReplies.isEmpty else {
            return
        }

        unreadCount += visibleReplies.count
        refreshStatusItem()
        enqueueToasts(for: visibleReplies)
    }

    var recentRepliesForTesting: [AgentReplyEvent] {
        recentReplyStore.items
    }

    var unreadCountForTesting: Int {
        unreadCount
    }

    var runtimeStatusTitleForTesting: String {
        runtimeStatus.title
    }

    var menuItemTitlesForTesting: [String] {
        menu.items.map(\.title)
    }

    private func applyRuntimeStatus(_ status: SessionReplyMonitor.Status) {
        let nextStatus: RuntimeStatus

        switch status {
        case .watchingNormally:
            nextStatus = .watchingNormally
        case .sessionFolderMissing:
            nextStatus = .sessionFolderMissing(
                NSString(string: sessionRootDirectory.path).abbreviatingWithTildeInPath
            )
        case .pollingError(let message):
            nextStatus = .pollingError(message)
        }

        guard nextStatus != runtimeStatus else {
            return
        }

        runtimeStatus = nextStatus
        rebuildMenu()
    }
}
