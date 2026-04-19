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

@Test
func reusesCachedEntriesWhenModificationDateDoesNotChange() {
    let indexURL = URL(fileURLWithPath: "/tmp/session-index.jsonl")
    let modificationDate = Date(timeIntervalSince1970: 1_000)
    var contentLoadCount = 0
    let snapshotProvider: (URL) -> IndexFileSnapshot? = { _ in
        return .init(
            modificationDate: modificationDate,
            fileSize: 56,
            fileIdentity: .init(volumeIdentifier: 1, fileIdentifier: 1),
            readContents: {
                contentLoadCount += 1
                return """
            {"id":"session-123","thread_name":"Background replies"}
            """.data(using: .utf8)
            }
        )
    }

    let resolver = SessionIndexResolver(
        indexURL: indexURL,
        fileSnapshotProvider: snapshotProvider
    )

    #expect(resolver.threadTitle(for: "session-123") == "Background replies")
    #expect(resolver.threadTitle(for: "session-123") == "Background replies")
    #expect(contentLoadCount == 1)
}

@Test
func reloadsEntriesWhenModificationDateChanges() {
    let indexURL = URL(fileURLWithPath: "/tmp/session-index.jsonl")
    let firstModificationDate = Date(timeIntervalSince1970: 1_000)
    let secondModificationDate = Date(timeIntervalSince1970: 2_000)
    var contentLoadCount = 0
    var currentData = """
    {"id":"session-123","thread_name":"Background replies"}
    """.data(using: .utf8)
    var currentModificationDate = firstModificationDate
    var currentFileSize: Int64 = 56
    let snapshotProvider: (URL) -> IndexFileSnapshot? = { _ in
        return .init(
            modificationDate: currentModificationDate,
            fileSize: currentFileSize,
            fileIdentity: .init(volumeIdentifier: 1, fileIdentifier: 1),
            readContents: {
                contentLoadCount += 1
                return currentData
            }
        )
    }

    let resolver = SessionIndexResolver(
        indexURL: indexURL,
        fileSnapshotProvider: snapshotProvider
    )

    #expect(resolver.threadTitle(for: "session-123") == "Background replies")

    currentData = """
    {"id":"session-123","thread_name":"Updated thread"}
    """.data(using: .utf8)
    currentModificationDate = secondModificationDate
    currentFileSize = 51

    #expect(resolver.threadTitle(for: "session-123") == "Updated thread")
    #expect(contentLoadCount == 2)
}

@Test
func clearsCachedEntriesWhenFileDisappears() {
    let indexURL = URL(fileURLWithPath: "/tmp/session-index.jsonl")
    var contentLoadCount = 0
    var fileExists = true
    var currentData = """
    {"id":"session-123","thread_name":"Background replies"}
    """.data(using: .utf8)
    let snapshotProvider: (URL) -> IndexFileSnapshot? = { _ in
        guard fileExists else {
            return nil
        }

        return .init(
            modificationDate: Date(timeIntervalSince1970: 1_000),
            fileSize: 56,
            fileIdentity: .init(volumeIdentifier: 1, fileIdentifier: 1),
            readContents: {
                contentLoadCount += 1
                return currentData
            }
        )
    }

    let resolver = SessionIndexResolver(
        indexURL: indexURL,
        fileSnapshotProvider: snapshotProvider
    )

    #expect(resolver.threadTitle(for: "session-123") == "Background replies")

    fileExists = false
    #expect(resolver.threadTitle(for: "session-123") == nil)
    #expect(contentLoadCount == 1)

    fileExists = true
    currentData = """
    {"id":"session-123","thread_name":"Fresh thread"}
    """.data(using: .utf8)

    #expect(resolver.threadTitle(for: "session-123") == "Fresh thread")
    #expect(contentLoadCount == 2)
}

@Test
func reloadsEntriesWhenModificationDateStaysTheSameButSizeChanges() {
    let indexURL = URL(fileURLWithPath: "/tmp/session-index.jsonl")
    let modificationDate = Date(timeIntervalSince1970: 1_000)
    var contentLoadCount = 0
    var currentData = """
    {"id":"session-123","thread_name":"Background replies"}
    """.data(using: .utf8)
    var currentFileSize: Int64 = 56
    let snapshotProvider: (URL) -> IndexFileSnapshot? = { _ in
        return .init(
            modificationDate: modificationDate,
            fileSize: currentFileSize,
            fileIdentity: .init(volumeIdentifier: 1, fileIdentifier: 1),
            readContents: {
                contentLoadCount += 1
                return currentData
            }
        )
    }

    let resolver = SessionIndexResolver(
        indexURL: indexURL,
        fileSnapshotProvider: snapshotProvider
    )

    #expect(resolver.threadTitle(for: "session-123") == "Background replies")

    currentData = """
    {"id":"session-123","thread_name":"A much longer updated thread title"}
    """.data(using: .utf8)
    currentFileSize = 72

    #expect(resolver.threadTitle(for: "session-123") == "A much longer updated thread title")
    #expect(contentLoadCount == 2)
}

@Test
func reloadsEntriesWhenSameSizeRewriteKeepsModificationDateButChangesFileIdentity() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let indexURL = root.appendingPathComponent("session_index.jsonl")
    let fixedModificationDate = Date(timeIntervalSince1970: 1_000)
    let originalContents = """
    {"id":"session-123","thread_name":"Alpha title here","updated_at":"2026-04-07T20:31:37.477333Z"}
    """
    let replacementContents = """
    {"id":"session-123","thread_name":"Bravo title here","updated_at":"2026-04-07T20:31:37.477333Z"}
    """

    #expect(originalContents.utf8.count == replacementContents.utf8.count)

    try originalContents.write(to: indexURL, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.modificationDate: fixedModificationDate], ofItemAtPath: indexURL.path)
    let originalIdentity = try fileIdentity(for: indexURL)

    let resolver = SessionIndexResolver(indexURL: indexURL)
    #expect(resolver.threadTitle(for: "session-123") == "Alpha title here")

    try replacementContents.write(to: indexURL, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.modificationDate: fixedModificationDate], ofItemAtPath: indexURL.path)
    let replacementIdentity = try fileIdentity(for: indexURL)

    #expect(originalIdentity != replacementIdentity)
    #expect(resolver.threadTitle(for: "session-123") == "Bravo title here")
}

private func fileIdentity(for url: URL) throws -> (UInt64?, UInt64) {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    let volumeIdentifier = unsignedInteger(from: attributes[.systemNumber])
    guard let fileIdentifier = unsignedInteger(from: attributes[.systemFileNumber]) else {
        throw NSError(domain: "SessionIndexResolverTests", code: 1)
    }

    return (volumeIdentifier, fileIdentifier)
}

private func unsignedInteger(from value: Any?) -> UInt64? {
    if let number = value as? NSNumber {
        return number.uint64Value
    }
    if let value = value as? UInt64 {
        return value
    }
    if let value = value as? UInt {
        return UInt64(value)
    }
    if let value = value as? Int {
        return UInt64(exactly: value)
    }
    if let value = value as? Int64 {
        return UInt64(exactly: value)
    }

    return nil
}
