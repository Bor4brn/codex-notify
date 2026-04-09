import Foundation

public enum NotificationFormatter {
    public static func title(for event: AgentReplyEvent) -> String {
        event.threadTitle ?? "Codex Reply"
    }

    public static func phaseLabel(for phase: AgentReplyPhase) -> String {
        switch phase {
        case .commentary:
            return "Commentary"
        case .finalAnswer:
            return "Final"
        }
    }

    public static func body(for event: AgentReplyEvent, limit: Int = 140) -> String {
        let normalized = singleLineSnippet(for: event.message)

        guard normalized.count > limit else {
            return normalized
        }

        return String(normalized.prefix(limit))
    }

    public static func recentReplyTitle(for event: AgentReplyEvent, limit: Int = 80) -> String {
        let prefix = "[\(phaseLabel(for: event.phase))]"
        let rawTitle = "\(prefix) \(title(for: event))"

        guard rawTitle.count > limit else {
            return rawTitle
        }

        return String(rawTitle.prefix(limit))
    }

    public static func singleLineSnippet(for message: String) -> String {
        message
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
