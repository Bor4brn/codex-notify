import Foundation
import Testing
@testable import CodexNotifyKit

@Test
func buildsToastPayloadFromReplyEvent() {
    let event = AgentReplyEvent(
        timestamp: "2026-04-09T10:00:00Z",
        phase: .commentary,
        message: "First line\n second line",
        threadTitle: "Toast queue"
    )

    let payload = ToastPayload(reply: event)

    #expect(payload.title == "Toast queue")
    #expect(payload.phaseLabel == "Commentary")
    #expect(payload.snippet == "First line second line")
    #expect(payload.reply == event)
}

@Test
func fallsBackToCodexReplyAndTruncatesSnippet() {
    let event = AgentReplyEvent(
        timestamp: "2026-04-09T10:00:00Z",
        phase: .finalAnswer,
        message: String(repeating: "abcd ", count: 50)
    )

    let payload = ToastPayload(reply: event, snippetLimit: 60)

    #expect(payload.title == "Codex Reply")
    #expect(payload.phaseLabel == "Final")
    #expect(payload.snippet.count == 60)
}

@Test
func privacyModeToastPayloadOmitsSnippetAndPhase() {
    let event = AgentReplyEvent(
        timestamp: "2026-04-09T10:00:00Z",
        phase: .finalAnswer,
        message: "secret body",
        threadTitle: "Private thread"
    )

    let payload = ToastPayload(reply: event, privacyModeEnabled: true)

    #expect(payload.title == "Private thread")
    #expect(payload.snippet == "")
    #expect(payload.phaseLabel == nil)
}
