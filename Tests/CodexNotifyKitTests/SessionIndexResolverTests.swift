import Foundation
import Testing
@testable import CodexNotifyKit

@Test
func resolvesThreadTitlesFromSessionIndexEntries() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let indexURL = root.appendingPathComponent("session_index.jsonl")
    try """
    {"id":"session-123","thread_name":"Background replies","updated_at":"2026-04-07T20:31:37.477333Z"}
    {"id":"session-999","thread_name":"Other thread","updated_at":"2026-04-07T20:31:37.477333Z"}
    """.write(to: indexURL, atomically: true, encoding: .utf8)

    let resolver = SessionIndexResolver(indexURL: indexURL)

    #expect(resolver.threadTitle(for: "session-123") == "Background replies")
    #expect(resolver.threadTitle(for: "missing") == nil)
}
