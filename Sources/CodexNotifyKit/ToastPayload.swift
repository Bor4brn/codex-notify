import Foundation

public struct ToastPayload: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let phaseLabel: String
    public let snippet: String
    public let reply: AgentReplyEvent

    public init(reply: AgentReplyEvent, snippetLimit: Int = 140) {
        self.id = "\(reply.timestamp)|\(reply.phase.rawValue)|\(reply.message)"
        self.title = NotificationFormatter.title(for: reply)
        self.phaseLabel = NotificationFormatter.phaseLabel(for: reply.phase)
        self.snippet = NotificationFormatter.body(for: reply, limit: snippetLimit)
        self.reply = reply
    }
}
