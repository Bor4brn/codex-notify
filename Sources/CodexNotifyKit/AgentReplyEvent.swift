import Foundation

public enum AgentReplyPhase: String, Decodable, Sendable {
    case commentary
    case finalAnswer = "final_answer"
}

public struct AgentReplyEvent: Equatable, Sendable {
    public let timestamp: String
    public let phase: AgentReplyPhase
    public let message: String
    public let sessionID: String?
    public let threadTitle: String?
    public let transcriptURL: URL?

    public init(
        timestamp: String,
        phase: AgentReplyPhase,
        message: String,
        sessionID: String? = nil,
        threadTitle: String? = nil,
        transcriptURL: URL? = nil
    ) {
        self.timestamp = timestamp
        self.phase = phase
        self.message = message
        self.sessionID = sessionID
        self.threadTitle = threadTitle
        self.transcriptURL = transcriptURL
    }
}
