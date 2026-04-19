import Foundation
import Testing
@testable import CodexNotifyKit

@Test
func keepsNewestRepliesFirst() {
    let store = RecentReplyStore(capacity: 5)

    let first = AgentReplyEvent(
        timestamp: "2026-04-07T20:31:53.871Z",
        phase: .commentary,
        message: "first",
        sessionID: "session-1",
        threadTitle: "Thread 1",
        transcriptURL: URL(fileURLWithPath: "/tmp/one.jsonl")
    )
    let second = AgentReplyEvent(
        timestamp: "2026-04-07T20:32:53.871Z",
        phase: .finalAnswer,
        message: "second",
        sessionID: "session-2",
        threadTitle: "Thread 2",
        transcriptURL: URL(fileURLWithPath: "/tmp/two.jsonl")
    )

    store.record(first)
    store.record(second)

    #expect(store.items.map(\.message) == ["second", "first"])
}

@Test
func capsStoredRepliesAtConfiguredCapacity() {
    let store = RecentReplyStore(capacity: 2)

    for index in 1...3 {
        store.record(
            AgentReplyEvent(
                timestamp: "2026-04-07T20:3\(index):53.871Z",
                phase: .commentary,
                message: "reply-\(index)",
                sessionID: "session-\(index)",
                threadTitle: "Thread \(index)",
                transcriptURL: URL(fileURLWithPath: "/tmp/\(index).jsonl")
            )
        )
    }

    #expect(store.items.map(\.message) == ["reply-3", "reply-2"])
}

@Test
func ignoresDuplicateLogicalReplies() {
    let store = RecentReplyStore(capacity: 5)

    let reply = AgentReplyEvent(
        timestamp: "2026-04-07T20:31:53.871Z",
        phase: .commentary,
        message: "same",
        sessionID: "session-1",
        threadTitle: "Thread 1",
        transcriptURL: URL(fileURLWithPath: "/tmp/one.jsonl")
    )

    store.record(reply)
    store.record(reply)

    #expect(store.items.count == 1)
}

@Test
func clearRemovesStoredReplies() {
    let store = RecentReplyStore(capacity: 3)
    store.record(
        AgentReplyEvent(
            timestamp: "2026-04-09T10:00:00Z",
            phase: .finalAnswer,
            message: "one"
        )
    )

    store.clear()

    #expect(store.items.isEmpty)
}
