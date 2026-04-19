import Foundation

public enum PrivacyMode {
    public static func allowsReply(_ phase: AgentReplyPhase, isEnabled: Bool) -> Bool {
        guard isEnabled else {
            return true
        }

        return phase == .finalAnswer
    }
}
