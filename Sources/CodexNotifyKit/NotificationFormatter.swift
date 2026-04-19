import Foundation

public enum NotificationFormatter {
    public static func title(for event: AgentReplyEvent) -> String {
        event.threadTitle ?? "Codex Reply"
    }

    public static func title(for event: AgentReplyEvent, privacyModeEnabled: Bool) -> String {
        title(for: event)
    }

    public static func phaseLabel(for phase: AgentReplyPhase) -> String {
        switch phase {
        case .commentary:
            return "Commentary"
        case .finalAnswer:
            return "Final"
        }
    }

    public static func phaseLabel(for phase: AgentReplyPhase, privacyModeEnabled: Bool) -> String? {
        guard !privacyModeEnabled else {
            return nil
        }

        return phaseLabel(for: phase)
    }

    public static func body(for event: AgentReplyEvent, limit: Int = 140) -> String {
        let normalized = singleLineSnippet(for: event.message)

        guard normalized.count > limit else {
            return normalized
        }

        return String(normalized.prefix(limit))
    }

    public static func body(
        for event: AgentReplyEvent,
        privacyModeEnabled: Bool,
        limit: Int = 140
    ) -> String {
        guard !privacyModeEnabled else {
            return ""
        }

        return body(for: event, limit: limit)
    }

    public static func recentReplyTitle(for event: AgentReplyEvent, limit: Int = 80) -> String {
        let prefix = "[\(phaseLabel(for: event.phase))]"
        let rawTitle = "\(prefix) \(title(for: event))"

        guard rawTitle.count > limit else {
            return rawTitle
        }

        return String(rawTitle.prefix(limit))
    }

    public static func recentReplyTitle(
        for event: AgentReplyEvent,
        privacyModeEnabled: Bool,
        limit: Int = 80
    ) -> String {
        let rawTitle: String
        if let phaseLabel = phaseLabel(for: event.phase, privacyModeEnabled: privacyModeEnabled) {
            rawTitle = "[\(phaseLabel)] \(title(for: event, privacyModeEnabled: privacyModeEnabled))"
        } else {
            rawTitle = title(for: event, privacyModeEnabled: privacyModeEnabled)
        }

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
