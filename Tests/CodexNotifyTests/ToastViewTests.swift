import AppKit
import Testing
@testable import CodexNotify

@MainActor
@Test
func toastViewUsesGlossyFloatingCardDefaults() {
    let view = ToastView(frame: .zero)

    #expect(ToastView.preferredWidth == 356)
    #expect(view.material == .hudWindow)
    #expect(view.layer?.cornerRadius == 18)
}

@MainActor
@Test
func toastViewAppliesRoundedMaskToVisualEffectSurface() {
    let view = ToastView(frame: NSRect(x: 0, y: 0, width: ToastView.preferredWidth, height: 92))

    view.layoutSubtreeIfNeeded()

    #expect(view.maskImage != nil)
}
