import Foundation
import Testing
@testable import CodexNotifyKit

@Test
func parsesFinalAnswerAgentMessages() throws {
    let line = """
    {"timestamp":"2026-04-07T20:31:53.871Z","type":"event_msg","payload":{"type":"agent_message","message":"Done.","phase":"final_answer","memory_citation":null}}
    """

    let event = try #require(SessionTranscriptParser.parse(line: line))

    #expect(event.phase == .finalAnswer)
    #expect(event.message == "Done.")
    #expect(event.timestamp == "2026-04-07T20:31:53.871Z")
}

@Test
func parsesCommentaryAgentMessages() throws {
    let commentary = """
    {"timestamp":"2026-04-07T20:31:32.801Z","type":"event_msg","payload":{"type":"agent_message","message":"Checking...","phase":"commentary","memory_citation":null}}
    """

    let event = try #require(SessionTranscriptParser.parse(line: commentary))

    #expect(event.message == "Checking...")
    #expect(event.timestamp == "2026-04-07T20:31:32.801Z")
}

@Test
func parsesAssistantResponseItems() throws {
    let commentary = """
    {"timestamp":"2026-04-07T20:31:32.801Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Checking..."}],"phase":"commentary"}}
    """
    let finalAnswer = """
    {"timestamp":"2026-04-07T20:31:53.871Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Done."}],"phase":"final_answer"}}
    """

    let commentaryEvent = try #require(SessionTranscriptParser.parse(line: commentary))
    let finalEvent = try #require(SessionTranscriptParser.parse(line: finalAnswer))

    #expect(commentaryEvent.phase == .commentary)
    #expect(commentaryEvent.message == "Checking...")
    #expect(finalEvent.phase == .finalAnswer)
    #expect(finalEvent.message == "Done.")
}

@Test
func ignoresNonAgentEvents() throws {
    let reasoning = """
    {"timestamp":"2026-04-07T20:31:32.801Z","type":"response_item","payload":{"type":"reasoning","summary":[{"type":"summary_text","text":"Thinking"}]}}
    """
    let userMessage = """
    {"timestamp":"2026-04-07T20:31:28.457Z","type":"event_msg","payload":{"type":"user_message","message":"hello"}}
    """

    #expect(SessionTranscriptParser.parse(line: reasoning) == nil)
    #expect(SessionTranscriptParser.parse(line: userMessage) == nil)
}
