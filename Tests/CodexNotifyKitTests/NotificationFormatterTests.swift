import Foundation
import Testing
@testable import CodexNotifyKit

@Test
func formatsThreadTitleAndSingleLineSnippet() {
    let event = AgentReplyEvent(
        timestamp: "2026-04-07T20:31:53.871Z",
        phase: .commentary,
        message: "First line\n  second line\tthird line",
        sessionID: "session-123",
        threadTitle: "Background replies"
    )

    #expect(NotificationFormatter.title(for: event) == "Background replies")
    #expect(NotificationFormatter.body(for: event, limit: 80) == "First line second line third line")
    #expect(NotificationFormatter.phaseLabel(for: event.phase) == "Commentary")
    #expect(NotificationFormatter.recentReplyTitle(for: event) == "[Commentary] Background replies")
}

@Test
func truncatesLongNotificationBody() {
    let event = AgentReplyEvent(
        timestamp: "2026-04-07T20:31:53.871Z",
        phase: .finalAnswer,
        message: String(repeating: "abcd ", count: 50),
        sessionID: "session-123",
        threadTitle: nil
    )

    let body = NotificationFormatter.body(for: event, limit: 40)
    #expect(body.count == 40)
    #expect(NotificationFormatter.phaseLabel(for: event.phase) == "Final")
    #expect(NotificationFormatter.recentReplyTitle(for: event) == "[Final] Codex Reply")
}

@Test
func privacyModeUsesOnlyThreadTitleAndHidesBody() {
    let event = AgentReplyEvent(
        timestamp: "2026-04-09T10:00:00Z",
        phase: .finalAnswer,
        message: "secret body",
        threadTitle: "Private thread"
    )

    #expect(NotificationFormatter.title(for: event, privacyModeEnabled: true) == "Private thread")
    #expect(NotificationFormatter.body(for: event, privacyModeEnabled: true) == "")
    #expect(NotificationFormatter.phaseLabel(for: .finalAnswer, privacyModeEnabled: true) == nil)
    #expect(NotificationFormatter.recentReplyTitle(for: event, privacyModeEnabled: true) == "Private thread")
}

@Test
func privacyModePolicyAllowsOnlyFinalAnswers() {
    #expect(PrivacyMode.allowsReply(.commentary, isEnabled: true) == false)
    #expect(PrivacyMode.allowsReply(.finalAnswer, isEnabled: true) == true)
    #expect(PrivacyMode.allowsReply(.commentary, isEnabled: false) == true)
}
