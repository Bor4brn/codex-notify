import Foundation

public final class RecentReplyStore {
    private let capacity: Int
    private var keys: Set<ReplyKey> = []

    public private(set) var items: [AgentReplyEvent] = []

    public init(capacity: Int = 10) {
        self.capacity = max(1, capacity)
    }

    public func record(_ reply: AgentReplyEvent) {
        let key = ReplyKey(reply: reply)
        guard !keys.contains(key) else {
            return
        }

        items.insert(reply, at: 0)
        keys.insert(key)

        while items.count > capacity {
            let removed = items.removeLast()
            keys.remove(ReplyKey(reply: removed))
        }
    }

    public func clear() {
        items.removeAll(keepingCapacity: true)
        keys.removeAll(keepingCapacity: true)
    }
}

private struct ReplyKey: Hashable {
    let timestamp: String
    let phase: AgentReplyPhase
    let message: String
    let transcriptPath: String?

    init(reply: AgentReplyEvent) {
        timestamp = reply.timestamp
        phase = reply.phase
        message = reply.message
        transcriptPath = reply.transcriptURL?.path
    }
}
