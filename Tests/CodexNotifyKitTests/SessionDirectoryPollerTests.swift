import Foundation
import Testing
@testable import CodexNotifyKit

private let sampleSessionCWD = "/tmp/codex-notify-fixture"

private func stringProperty(named name: String, of value: Any) -> String? {
    let mirror = Mirror(reflecting: value)

    guard let child = mirror.children.first(where: { $0.label == name }) else {
        return nil
    }

    let childMirror = Mirror(reflecting: child.value)
    if childMirror.displayStyle == .optional {
        return childMirror.children.first?.value as? String
    }

    return child.value as? String
}

@Test
func waitsForCompletedAssistantReplyBeforeReturningEvent() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let dayDirectory = root
        .appendingPathComponent("2026", isDirectory: true)
        .appendingPathComponent("04", isDirectory: true)
        .appendingPathComponent("07", isDirectory: true)
    try FileManager.default.createDirectory(at: dayDirectory, withIntermediateDirectories: true)

    let sessionIndexURL = root.appendingPathComponent("session_index.jsonl")
    try """
    {"id":"session-123","thread_name":"Background replies","updated_at":"2026-04-07T20:31:37.477333Z"}
    """.write(to: sessionIndexURL, atomically: true, encoding: .utf8)

    let fileURL = dayDirectory.appendingPathComponent("rollout-1.jsonl")
    let resolvedFilePath = fileURL.resolvingSymlinksInPath().path
    try """
    {"timestamp":"2026-04-07T20:31:28.450Z","type":"session_meta","payload":{"id":"session-123","timestamp":"2026-04-07T20:29:38.036Z","cwd":"\(sampleSessionCWD)"}}
    {"timestamp":"2026-04-07T20:31:32.801Z","type":"event_msg","payload":{"type":"agent_message","message":"old","phase":"final_answer"}}
    """.write(to: fileURL, atomically: true, encoding: .utf8)

    let poller = SessionDirectoryPoller(
        rootDirectory: root,
        sessionIndexResolver: SessionIndexResolver(indexURL: sessionIndexURL),
        now: {
            ISO8601DateFormatter().date(from: "2026-04-07T12:00:00Z")!
        }
    )

    try poller.prime()
    let firstPoll = try poller.poll()
    #expect(firstPoll.isEmpty)

    let eventMessage = """
    {"timestamp":"2026-04-07T20:31:33.801Z","type":"event_msg","payload":{"type":"agent_message","message":"new","phase":"final_answer"}}
    """ + "\n"
    let handle = try FileHandle(forWritingTo: fileURL)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(eventMessage.utf8))
    try handle.close()

    let secondPoll = try poller.poll()
    #expect(secondPoll.isEmpty)

    let responseItem = """
    {"timestamp":"2026-04-07T20:31:34.801Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"new and complete"}],"phase":"final_answer"}}
    """ + "\n"
    let completionHandle = try FileHandle(forWritingTo: fileURL)
    try completionHandle.seekToEnd()
    try completionHandle.write(contentsOf: Data(responseItem.utf8))
    try completionHandle.close()

    let thirdPoll = try poller.poll()
    #expect(thirdPoll.map(\.message) == ["new and complete"])
    #expect(thirdPoll.allSatisfy { stringProperty(named: "sessionID", of: $0) == "session-123" })
    #expect(thirdPoll.allSatisfy { stringProperty(named: "threadTitle", of: $0) == "Background replies" })
    #expect(thirdPoll.map { $0.transcriptURL?.path } == [resolvedFilePath])
}

@Test
func returnsAppendedAssistantResponseItemsWithSessionMetadata() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let dayDirectory = root
        .appendingPathComponent("2026", isDirectory: true)
        .appendingPathComponent("04", isDirectory: true)
        .appendingPathComponent("07", isDirectory: true)
    try FileManager.default.createDirectory(at: dayDirectory, withIntermediateDirectories: true)

    let sessionIndexURL = root.appendingPathComponent("session_index.jsonl")
    try """
    {"id":"session-123","thread_name":"Background replies","updated_at":"2026-04-07T20:31:37.477333Z"}
    """.write(to: sessionIndexURL, atomically: true, encoding: .utf8)

    let fileURL = dayDirectory.appendingPathComponent("rollout-1.jsonl")
    let resolvedFilePath = fileURL.resolvingSymlinksInPath().path
    try """
    {"timestamp":"2026-04-07T20:31:28.450Z","type":"session_meta","payload":{"id":"session-123","timestamp":"2026-04-07T20:29:38.036Z","cwd":"\(sampleSessionCWD)"}}
    """.write(to: fileURL, atomically: true, encoding: .utf8)

    let poller = SessionDirectoryPoller(
        rootDirectory: root,
        sessionIndexResolver: SessionIndexResolver(indexURL: sessionIndexURL),
        now: {
            ISO8601DateFormatter().date(from: "2026-04-07T12:00:00Z")!
        }
    )

    try poller.prime()

    let appended = """
    {"timestamp":"2026-04-07T20:31:33.801Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"new"}],"phase":"final_answer"}}
    {"timestamp":"2026-04-07T20:31:34.801Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"progress update"}],"phase":"commentary"}}
    """ + "\n"
    let handle = try FileHandle(forWritingTo: fileURL)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(appended.utf8))
    try handle.close()

    let replies = try poller.poll()
    #expect(replies.map(\.message) == ["new", "progress update"])
    #expect(replies.allSatisfy { stringProperty(named: "sessionID", of: $0) == "session-123" })
    #expect(replies.allSatisfy { stringProperty(named: "threadTitle", of: $0) == "Background replies" })
    #expect(replies.map { $0.transcriptURL?.path } == [resolvedFilePath, resolvedFilePath])
}

@Test
func prefersResponseItemsWhenCodexWritesDuplicateAssistantMessages() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let dayDirectory = root
        .appendingPathComponent("2026", isDirectory: true)
        .appendingPathComponent("04", isDirectory: true)
        .appendingPathComponent("07", isDirectory: true)
    try FileManager.default.createDirectory(at: dayDirectory, withIntermediateDirectories: true)

    let sessionIndexURL = root.appendingPathComponent("session_index.jsonl")
    try """
    {"id":"session-123","thread_name":"Background replies","updated_at":"2026-04-07T20:31:37.477333Z"}
    """.write(to: sessionIndexURL, atomically: true, encoding: .utf8)

    let fileURL = dayDirectory.appendingPathComponent("rollout-1.jsonl")
    try """
    {"timestamp":"2026-04-07T20:31:28.450Z","type":"session_meta","payload":{"id":"session-123","timestamp":"2026-04-07T20:29:38.036Z","cwd":"\(sampleSessionCWD)"}}
    """.write(to: fileURL, atomically: true, encoding: .utf8)

    let poller = SessionDirectoryPoller(
        rootDirectory: root,
        sessionIndexResolver: SessionIndexResolver(indexURL: sessionIndexURL),
        now: {
            ISO8601DateFormatter().date(from: "2026-04-07T12:00:00Z")!
        }
    )

    try poller.prime()

    let appended = """
    {"timestamp":"2026-04-07T20:31:33.801Z","type":"event_msg","payload":{"type":"agent_message","message":"new","phase":"final_answer"}}
    {"timestamp":"2026-04-07T20:31:33.802Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"new"}],"phase":"final_answer"}}
    """ + "\n"
    let handle = try FileHandle(forWritingTo: fileURL)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(appended.utf8))
    try handle.close()

    let replies = try poller.poll()
    #expect(replies.map(\.message) == ["new"])
    #expect(replies.map(\.phase) == [.finalAnswer])
}

@Test
func fallsBackToTaskCompleteWhenResponseItemDoesNotArrive() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let dayDirectory = root
        .appendingPathComponent("2026", isDirectory: true)
        .appendingPathComponent("04", isDirectory: true)
        .appendingPathComponent("07", isDirectory: true)
    try FileManager.default.createDirectory(at: dayDirectory, withIntermediateDirectories: true)

    let sessionIndexURL = root.appendingPathComponent("session_index.jsonl")
    try """
    {"id":"session-123","thread_name":"Background replies","updated_at":"2026-04-07T20:31:37.477333Z"}
    """.write(to: sessionIndexURL, atomically: true, encoding: .utf8)

    let fileURL = dayDirectory.appendingPathComponent("rollout-1.jsonl")
    let resolvedFilePath = fileURL.resolvingSymlinksInPath().path
    try """
    {"timestamp":"2026-04-07T20:31:28.450Z","type":"session_meta","payload":{"id":"session-123","timestamp":"2026-04-07T20:29:38.036Z","cwd":"\(sampleSessionCWD)"}}
    """.write(to: fileURL, atomically: true, encoding: .utf8)

    let poller = SessionDirectoryPoller(
        rootDirectory: root,
        sessionIndexResolver: SessionIndexResolver(indexURL: sessionIndexURL),
        now: {
            ISO8601DateFormatter().date(from: "2026-04-07T12:00:00Z")!
        }
    )

    try poller.prime()

    let eventMessage = """
    {"timestamp":"2026-04-07T20:31:33.801Z","type":"event_msg","payload":{"type":"agent_message","message":"partial","phase":"final_answer"}}
    """ + "\n"
    let handle = try FileHandle(forWritingTo: fileURL)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(eventMessage.utf8))
    try handle.close()

    let secondPoll = try poller.poll()
    #expect(secondPoll.isEmpty)

    let taskComplete = """
    {"timestamp":"2026-04-07T20:31:35.801Z","type":"event_msg","payload":{"type":"task_complete","turn_id":"turn-123","last_agent_message":"completed without response item"}}
    """ + "\n"
    let completionHandle = try FileHandle(forWritingTo: fileURL)
    try completionHandle.seekToEnd()
    try completionHandle.write(contentsOf: Data(taskComplete.utf8))
    try completionHandle.close()

    let thirdPoll = try poller.poll()
    #expect(thirdPoll.map(\.message) == ["completed without response item"])
    #expect(thirdPoll.map(\.phase) == [.finalAnswer])
    #expect(thirdPoll.allSatisfy { stringProperty(named: "sessionID", of: $0) == "session-123" })
    #expect(thirdPoll.allSatisfy { stringProperty(named: "threadTitle", of: $0) == "Background replies" })
    #expect(thirdPoll.map { $0.transcriptURL?.path } == [resolvedFilePath])
}
