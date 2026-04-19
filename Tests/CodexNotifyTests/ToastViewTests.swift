import AppKit
import Testing
@testable import CodexNotify
@testable import CodexNotifyKit

@MainActor
@Test
func configureWithPhaseAndSnippetShowsBadgeAndTooltipBreak() throws {
    let view = ToastView(frame: NSRect(x: 0, y: 0, width: ToastView.preferredWidth, height: 92))
    let payload = ToastPayload(
        reply: AgentReplyEvent(
            timestamp: "2026-04-09T10:00:00Z",
            phase: .commentary,
            message: "First line\nSecond line",
            threadTitle: "Toast queue"
        )
    )

    view.configure(with: payload)

    let phaseBackgroundView: NSView = try #require(mirrorChild(named: "phaseBackgroundView", of: view))
    let phaseLabel: NSTextField = try #require(mirrorChild(named: "phaseLabel", of: view))
    let snippetLabel: NSTextField = try #require(mirrorChild(named: "snippetLabel", of: view))

    #expect(phaseBackgroundView.isHidden == false)
    #expect(phaseLabel.stringValue == "Commentary")
    #expect(snippetLabel.stringValue == "First line Second line")
    #expect(view.toolTip == "Toast queue\nFirst line Second line")
}

@MainActor
@Test
func configureWithoutPhaseOrSnippetHidesBadgeAndUsesTitleTooltip() throws {
    let view = ToastView(frame: NSRect(x: 0, y: 0, width: ToastView.preferredWidth, height: 92))
    let payload = ToastPayload(
        reply: AgentReplyEvent(
            timestamp: "2026-04-09T10:00:00Z",
            phase: .finalAnswer,
            message: "",
            threadTitle: "Private thread",
            transcriptURL: nil
        ),
        privacyModeEnabled: true
    )

    view.configure(with: payload)

    let phaseBackgroundView: NSView = try #require(mirrorChild(named: "phaseBackgroundView", of: view))
    let phaseLabel: NSTextField = try #require(mirrorChild(named: "phaseLabel", of: view))
    let snippetLabel: NSTextField = try #require(mirrorChild(named: "snippetLabel", of: view))

    #expect(phaseBackgroundView.isHidden == true)
    #expect(phaseLabel.stringValue == "")
    #expect(snippetLabel.stringValue == "")
    #expect(view.toolTip == "Private thread")
}

private func mirrorChild<T>(named name: String, of object: Any) -> T? {
    Mirror(reflecting: object).children.first { $0.label == name }?.value as? T
}
