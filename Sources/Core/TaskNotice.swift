import Foundation

public enum TaskNotice {
    public enum Outcome: Equatable {
        case succeeded
        case failed
        case interrupted
        case waitingForAnswer
    }

    /// OpenCode TUI only alerts when the terminal is unfocused. For a desktop
    /// chat app that also means: focused, but looking at a different thread.
    public static func shouldAlert(appActive: Bool, viewingSession: Bool) -> Bool {
        !appActive || !viewingSession
    }

    public static func title(botName: String) -> String {
        let name = botName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "XBot" : name
    }

    public static func body(sessionTitle: String?, preview: String?, outcome: Outcome) -> String {
        switch outcome {
        case .interrupted:
            return ""
        case .failed:
            return "任务失败"
        case .waitingForAnswer:
            let previewText = ChatLogic.clipPreview(preview ?? "")
            if !previewText.isEmpty, previewText.caseInsensitiveCompare("Question") != .orderedSame {
                return previewText
            }
            return "等待回答"
        case .succeeded:
            let previewText = ChatLogic.clipPreview(preview ?? "")
            if !previewText.isEmpty { return previewText }
            if !ChatLogic.isPlaceholderTitle(sessionTitle) {
                return ChatLogic.clipPreview(sessionTitle ?? "")
            }
            return "任务已完成"
        }
    }
}
