import AppKit
import CodexNotifyKit

@MainActor
final class ToastPanelController: ToastPresenting {
    private enum Metrics {
        static let topMargin: CGFloat = 14
        static let trailingMargin: CGFloat = 14
        static let presentationOffset: CGFloat = 10
        static let minHeight: CGFloat = 80
        static let animationDuration: TimeInterval = 0.17
    }

    private enum PresentationError: LocalizedError {
        case noAvailableScreen

        var errorDescription: String? {
            switch self {
            case .noAvailableScreen:
                return "No visible screen available for toast presentation."
            }
        }
    }

    private let toastView = ToastView(frame: .zero)
    private var panel: ToastPanel?
    private var restingFrame: NSRect?

    func present(_ payload: ToastPayload, onClick: @escaping () -> Void) throws {
        guard let screen = resolveScreen() else {
            throw PresentationError.noAvailableScreen
        }

        let panel = self.panel ?? makePanel()
        self.panel = panel

        toastView.configure(with: payload)
        toastView.onClick = onClick

        let targetSize = measuredSize()
        let finalFrame = frame(for: targetSize, on: screen)
        let initialFrame = finalFrame.offsetBy(dx: 0, dy: Metrics.presentationOffset)
        restingFrame = finalFrame

        panel.setFrame(initialFrame, display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = Metrics.animationDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(finalFrame, display: true)
        }
    }

    func dismiss(completion: @escaping () -> Void) {
        guard let panel, panel.isVisible else {
            completion()
            return
        }

        let restFrame = restingFrame ?? panel.frame
        let finalFrame = restFrame.offsetBy(dx: 0, dy: Metrics.presentationOffset)

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Metrics.animationDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
            panel.animator().setFrame(finalFrame, display: true)
        }, completionHandler: {
            panel.orderOut(nil)
            panel.alphaValue = 1
            panel.setFrame(restFrame, display: false)
            completion()
        })
    }

    private func makePanel() -> ToastPanel {
        let panel = ToastPanel(
            contentRect: NSRect(x: 0, y: 0, width: ToastView.preferredWidth, height: Metrics.minHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = false
        panel.animationBehavior = .none
        panel.contentView = toastView
        return panel
    }

    private func measuredSize() -> NSSize {
        toastView.layoutSubtreeIfNeeded()
        let fittingSize = toastView.fittingSize
        return NSSize(width: ToastView.preferredWidth, height: max(Metrics.minHeight, fittingSize.height))
    }

    private func resolveScreen() -> NSScreen? {
        if let mainScreen = NSScreen.main {
            return mainScreen
        }

        let mouseLocation = NSEvent.mouseLocation
        if let mouseScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) {
            return mouseScreen
        }

        return NSScreen.screens.first
    }

    private func frame(for size: NSSize, on screen: NSScreen) -> NSRect {
        let visibleFrame = screen.visibleFrame
        let x = visibleFrame.maxX - size.width - Metrics.trailingMargin
        let y = visibleFrame.maxY - size.height - Metrics.topMargin
        return NSRect(origin: NSPoint(x: x, y: y), size: size)
    }
}

private final class ToastPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
