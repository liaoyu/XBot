import Foundation
import XBotCore

enum TaskNoticeTests {
    static func skipsAlertWhenWatchingFocusedSession() throws {
        try expect(!TaskNotice.shouldAlert(appActive: true, viewingSession: true))
        try expect(TaskNotice.shouldAlert(appActive: true, viewingSession: false))
        try expect(TaskNotice.shouldAlert(appActive: false, viewingSession: true))
        try expect(TaskNotice.shouldAlert(appActive: false, viewingSession: false))
    }

    static func bodyPrefersPreviewThenSessionTitle() throws {
        try expectEqual(
            TaskNotice.body(sessionTitle: "整理导出", preview: "改动已经落到分支上", outcome: .succeeded),
            "改动已经落到分支上"
        )
        try expectEqual(
            TaskNotice.body(sessionTitle: "整理导出", preview: "  ", outcome: .succeeded),
            "整理导出"
        )
        try expectEqual(
            TaskNotice.body(sessionTitle: "新对话", preview: nil, outcome: .succeeded),
            "任务已完成"
        )
        try expectEqual(
            TaskNotice.body(sessionTitle: "整理导出", preview: "oops", outcome: .failed),
            "任务失败"
        )
        try expectEqual(
            TaskNotice.body(sessionTitle: "整理导出", preview: "oops", outcome: .interrupted),
            ""
        )
        try expectEqual(
            TaskNotice.body(sessionTitle: "整理导出", preview: "需求确认", outcome: .waitingForAnswer),
            "需求确认"
        )
        try expectEqual(
            TaskNotice.body(sessionTitle: "整理导出", preview: "Question", outcome: .waitingForAnswer),
            "等待回答"
        )
        try expectEqual(
            TaskNotice.body(sessionTitle: "整理导出", preview: "  ", outcome: .waitingForAnswer),
            "等待回答"
        )
        try expectEqual(TaskNotice.title(botName: "  助手  "), "助手")
        try expectEqual(TaskNotice.title(botName: " "), "XBot")
    }
}
