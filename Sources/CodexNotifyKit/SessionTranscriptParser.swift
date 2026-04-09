import Foundation

public enum SessionTranscriptParser {
    public static func parse(line: String) -> AgentReplyEvent? {
        parseReply(line: line).map {
            AgentReplyEvent(
                timestamp: $0.timestamp,
                phase: $0.phase,
                message: $0.message
            )
        }
    }

    static func parseInProgressReply(line: String) -> ParsedReply? {
        guard let envelope = decode(line: line) else {
            return nil
        }

        return parseEventMessage(envelope)
    }

    static func parseCompletedReply(line: String) -> ParsedReply? {
        guard let envelope = decode(line: line) else {
            return nil
        }

        return parseResponseItem(envelope)
    }

    static func parseTaskCompletion(line: String) -> TaskCompletion? {
        guard
            let envelope = decode(line: line),
            envelope.type == "event_msg",
            envelope.payload.kind == "task_complete"
        else {
            return nil
        }

        let lastAgentMessage = (envelope.payload.lastAgentMessage ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lastAgentMessage.isEmpty else {
            return nil
        }

        return TaskCompletion(
            timestamp: envelope.timestamp,
            lastAgentMessage: lastAgentMessage
        )
    }

    public static func sessionIdentifier(line: String) -> String? {
        guard
            let envelope = decode(line: line),
            envelope.type == "session_meta"
        else {
            return nil
        }

        return envelope.payload.sessionID
    }

    private static func decode(line: String) -> LineEnvelope? {
        guard let data = line.data(using: .utf8) else {
            return nil
        }

        return try? JSONDecoder().decode(LineEnvelope.self, from: data)
    }

    static func parseReply(line: String) -> ParsedReply? {
        guard let envelope = decode(line: line) else {
            return nil
        }

        switch envelope.type {
        case "event_msg":
            return parseEventMessage(envelope)
        case "response_item":
            return parseResponseItem(envelope)
        default:
            return nil
        }
    }

    private static func parseEventMessage(_ envelope: LineEnvelope) -> ParsedReply? {
        guard
            envelope.payload.kind == "agent_message",
            let phase = envelope.payload.phase
        else {
            return nil
        }

        let message = (envelope.payload.message ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else {
            return nil
        }

        return ParsedReply(
            timestamp: envelope.timestamp,
            phase: phase,
            message: message,
            source: .eventMessage
        )
    }

    private static func parseResponseItem(_ envelope: LineEnvelope) -> ParsedReply? {
        guard
            envelope.payload.kind == "message",
            envelope.payload.role == "assistant",
            let phase = envelope.payload.phase
        else {
            return nil
        }

        let message = (envelope.payload.content ?? [])
            .compactMap { content in
                guard content.kind == "output_text" else {
                    return nil
                }

                return content.text
            }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !message.isEmpty else {
            return nil
        }

        return ParsedReply(
            timestamp: envelope.timestamp,
            phase: phase,
            message: message,
            source: .responseItem
        )
    }
}

struct ParsedReply: Equatable {
    let timestamp: String
    let phase: AgentReplyPhase
    let message: String
    let source: ReplySource
}

enum ReplySource: Equatable {
    case eventMessage
    case responseItem
    case taskComplete
}

struct TaskCompletion: Equatable {
    let timestamp: String
    let lastAgentMessage: String
}

private struct LineEnvelope: Decodable {
    let timestamp: String
    let type: String
    let payload: LinePayload
}

private struct LinePayload: Decodable {
    let kind: String?
    let message: String?
    let lastAgentMessage: String?
    let phase: AgentReplyPhase?
    let sessionID: String?
    let role: String?
    let content: [MessageContent]?

    enum CodingKeys: String, CodingKey {
        case kind = "type"
        case message
        case lastAgentMessage = "last_agent_message"
        case phase
        case sessionID = "id"
        case role
        case content
    }
}

private struct MessageContent: Decodable {
    let kind: String
    let text: String?

    enum CodingKeys: String, CodingKey {
        case kind = "type"
        case text
    }
}
