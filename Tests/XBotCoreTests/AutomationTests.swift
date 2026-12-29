import Foundation
import XBotCore

enum AutomationTests {
    static func parsesPromptCronAutomation() throws {
        let json = """
        {
          "data": [
            {
              "id": "aut_1",
              "name": "早报",
              "directory": "/tmp/bot-a",
              "status": "active",
              "tz": "Asia/Shanghai",
              "runCount": 3,
              "running": false,
              "nextDueAt": 1735545600000,
              "trigger": { "type": "cron", "cron": "0 9 * * 1-5" },
              "action": { "type": "prompt", "prompt": "写早报", "to": { "session": "ses_1" } },
              "time": { "created": 1, "updated": 2 }
            }
          ]
        }
        """.data(using: .utf8)!
        let items = AutomationLogic.automations(fromJSON: json)
        try expectEqual(items.count, 1)
        try expectEqual(items[0].id, "aut_1")
        try expectEqual(items[0].name, "早报")
        try expectEqual(items[0].status, .active)
        try expectEqual(items[0].runCount, 3)
        try expectEqual(items[0].trigger, .cron("0 9 * * 1-5"))
        try expectEqual(items[0].action, .prompt("写早报", sessionID: "ses_1"))
        try expectEqual(AutomationLogic.triggerSummary(items[0].trigger), "工作日 09:00")
        try expectEqual(AutomationLogic.statusLabel(items[0]), "进行中")
    }

    static func parsesAtEveryAndEventTriggers() throws {
        try expectEqual(
            AutomationLogic.trigger(from: ["type": "at", "at": "in 10 minutes"]),
            .at("in 10 minutes")
        )
        try expectEqual(
            AutomationLogic.trigger(from: ["type": "every", "every": "2 hours"]),
            .every("2 hours")
        )
        try expectEqual(
            AutomationLogic.trigger(from: ["type": "event", "server": "gmail", "event": "mail.received"]),
            .event(server: "gmail", name: "mail.received")
        )
        try expectEqual(AutomationLogic.triggerSummary(.at("in 10 minutes")), "10 分钟后")
        try expectEqual(AutomationLogic.triggerSummary(.every("1 hour")), "每小时")
        try expectEqual(AutomationLogic.triggerSummary(.cron("30 8 * * *")), "每天 08:30")
    }

    static func skipsIncompleteRows() throws {
        try expectNil(AutomationLogic.automation(from: ["id": "aut_1"]))
        try expectNil(AutomationLogic.automation(from: [
            "id": "aut_1",
            "name": "早报",
            "trigger": ["type": "cron"],
            "action": ["type": "prompt", "prompt": "写早报"],
        ]))
        try expectNil(AutomationLogic.action(from: ["type": "prompt", "prompt": "  "]))
    }

    static func isBoundMatchesPromptOrTopLevel() throws {
        let item = OCAutomation(
            id: "a",
            name: "早报",
            sessionID: "ses_top",
            directory: "/tmp",
            status: .active,
            trigger: .cron("0 9 * * *"),
            action: .prompt("写早报", sessionID: "ses_prompt")
        )
        try expect(AutomationLogic.isBound(item, toSession: "ses_top"))
        try expect(AutomationLogic.isBound(item, toSession: "ses_prompt"))
        try expect(!AutomationLogic.isBound(item, toSession: "ses_other"))
        try expect(!AutomationLogic.isBound(item, toSession: ""))
        try expectEqual(
            AutomationLogic.automations([item], boundTo: ["ses_prompt"]).map(\.id),
            ["a"]
        )
        try expectEqual(AutomationLogic.automations([item], boundTo: ["ses_other"]).count, 0)
    }

    static func boundSessionIDsIncludePromptAndTopLevel() throws {
        let items = [
            OCAutomation(
                id: "a",
                name: "早报",
                sessionID: "ses_top",
                directory: "/tmp",
                status: .active,
                trigger: .cron("0 9 * * *"),
                action: .prompt("写早报", sessionID: "ses_prompt")
            ),
            OCAutomation(
                id: "b",
                name: "结束",
                sessionID: "ses_done",
                directory: "/tmp",
                status: .done,
                trigger: .cron("0 9 * * *"),
                action: .prompt("结束", sessionID: "ses_done")
            ),
            OCAutomation(
                id: "c",
                name: "暂停",
                directory: "/tmp",
                status: .paused,
                trigger: .cron("0 9 * * *"),
                action: .prompt("继续", sessionID: "ses_paused")
            ),
        ]
        try expectEqual(AutomationLogic.boundSessionIDs(items), ["ses_top", "ses_prompt", "ses_paused"])
    }

    static func belongsComparesResolvedPaths() throws {
        let item = OCAutomation(
            id: "aut_1",
            name: "早报",
            directory: "/tmp/bot-a",
            status: .active,
            trigger: .cron("0 9 * * *"),
            action: .prompt("写早报", sessionID: nil)
        )
        try expect(AutomationLogic.belongs(item, toDirectory: "/tmp/bot-a"))
        try expect(!AutomationLogic.belongs(item, toDirectory: "/tmp/bot-b"))
    }

    static func sortsRunningThenDueSoon() throws {
        let later = Date(timeIntervalSince1970: 200)
        let sooner = Date(timeIntervalSince1970: 100)
        let items = [
            OCAutomation(id: "done", name: "结束", directory: "/tmp", status: .done, trigger: .cron("0 9 * * *"), action: .prompt("x", sessionID: nil), nextDueAt: sooner),
            OCAutomation(id: "paused", name: "暂停", directory: "/tmp", status: .paused, trigger: .cron("0 9 * * *"), action: .prompt("x", sessionID: nil), nextDueAt: sooner),
            OCAutomation(id: "late", name: "稍后", directory: "/tmp", status: .active, trigger: .cron("0 9 * * *"), action: .prompt("x", sessionID: nil), nextDueAt: later),
            OCAutomation(id: "soon", name: "即将", directory: "/tmp", status: .active, trigger: .cron("0 9 * * *"), action: .prompt("x", sessionID: nil), nextDueAt: sooner),
            OCAutomation(id: "run", name: "运行", directory: "/tmp", status: .active, trigger: .cron("0 9 * * *"), action: .prompt("x", sessionID: nil), nextDueAt: later, running: true),
        ]
        try expectEqual(AutomationLogic.sorted(items).map(\.id), ["run", "soon", "late", "paused", "done"])
    }

    static func nextDueLabelUsesRelativeChinese() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        calendar.firstWeekday = 2
        let now = Date(timeIntervalSince1970: 1_735_372_800) // 2024-12-28 16:00 +8 Saturday
        try expectEqual(AutomationLogic.nextDueLabel(now.addingTimeInterval(-60), now: now, calendar: calendar), "已到期")
        try expectEqual(
            AutomationLogic.nextDueLabel(now.addingTimeInterval(90 * 60), now: now, calendar: calendar),
            "今天 17:30"
        )
        try expectEqual(
            AutomationLogic.nextDueLabel(now.addingTimeInterval(24 * 3600), now: now, calendar: calendar),
            "明天 16:00"
        )
    }

    static func createPayloadUsesPromptAndCron() throws {
        var draft = AutomationDraft()
        draft.name = "早报"
        draft.prompt = "写一份早报"
        draft.schedule = .weekdays
        draft.hour = 9
        draft.minute = 0
        let body = AutomationLogic.createPayload(draft, directory: "/tmp/bot-a", sessionID: nil, tz: "Asia/Shanghai")
        try expectEqual(body?["name"] as? String, "早报")
        try expectEqual(body?["directory"] as? String, "/tmp/bot-a")
        let trigger = body?["trigger"] as? [String: Any]
        try expectEqual(trigger?["type"] as? String, "cron")
        try expectEqual(trigger?["cron"] as? String, "0 9 * * 1-5")
        try expectEqual(trigger?["tz"] as? String, "Asia/Shanghai")
        let action = body?["action"] as? [String: Any]
        try expectEqual(action?["type"] as? String, "prompt")
        try expectEqual(action?["prompt"] as? String, "写一份早报")
        try expectNil(action?["to"])
        try expectNil(body?["sessionID"])
    }

    static func createPayloadAttachesSessionEvenWhenNotBound() throws {
        var draft = AutomationDraft()
        draft.prompt = "获取我提交的 pr 状态"
        draft.schedule = .every
        draft.everyAmount = 10
        draft.everyUnit = .minutes
        draft.bindCurrentSession = false
        let body = AutomationLogic.createPayload(
            draft,
            directory: "/tmp/bot-a",
            sessionID: "ses_auto",
            tz: "Asia/Shanghai"
        )
        try expectEqual(body?["sessionID"] as? String, "ses_auto")
        let action = body?["action"] as? [String: Any]
        let to = action?["to"] as? [String: Any]
        try expectEqual(to?["session"] as? String, "ses_auto")
        let trigger = body?["trigger"] as? [String: Any]
        try expectEqual(trigger?["type"] as? String, "every")
        try expectEqual(trigger?["every"] as? String, "10 minutes")
    }

    static func createPayloadBindsCurrentSession() throws {
        var draft = AutomationDraft()
        draft.prompt = "继续跟进"
        draft.schedule = .once
        draft.at = Date(timeIntervalSince1970: 1_735_372_800)
        draft.bindCurrentSession = true
        let body = AutomationLogic.createPayload(
            draft,
            directory: "/tmp/bot-a",
            sessionID: "ses_9",
            tz: "UTC"
        )
        try expectEqual(body?["name"] as? String, "继续跟进")
        try expectEqual(body?["sessionID"] as? String, "ses_9")
        let action = body?["action"] as? [String: Any]
        let to = action?["to"] as? [String: Any]
        try expectEqual(to?["session"] as? String, "ses_9")
        let trigger = body?["trigger"] as? [String: Any]
        try expectEqual(trigger?["type"] as? String, "at")
        try expect((trigger?["at"] as? String)?.contains("T") == true)
    }

    static func draftFromEveryAndWeekdays() throws {
        let every = OCAutomation(
            id: "aut_every",
            name: "盯 PR",
            directory: "/tmp",
            status: .active,
            trigger: .every("10 minutes"),
            action: .prompt("获取我提交的 pr 状态", sessionID: "ses_1")
        )
        let everyDraft = AutomationLogic.draft(from: every)
        try expectEqual(everyDraft.name, "盯 PR")
        try expectEqual(everyDraft.prompt, "获取我提交的 pr 状态")
        try expectEqual(everyDraft.schedule, .every)
        try expectEqual(everyDraft.everyAmount, 10)
        try expectEqual(everyDraft.everyUnit, .minutes)
        try expect(!everyDraft.bindCurrentSession)

        let weekdays = OCAutomation(
            id: "aut_cron",
            name: "早报",
            directory: "/tmp",
            status: .active,
            trigger: .cron("0 9 * * 1-5"),
            action: .prompt("写一份早报", sessionID: nil)
        )
        let weekdaysDraft = AutomationLogic.draft(from: weekdays)
        try expectEqual(weekdaysDraft.schedule, .weekdays)
        try expectEqual(weekdaysDraft.hour, 9)
        try expectEqual(weekdaysDraft.minute, 0)
        try expectEqual(AutomationLogic.boundSessionID(every), "ses_1")
        try expectNil(AutomationLogic.boundSessionID(weekdays))
    }

    static func updatePayloadKeepsSessionAndOmitsDirectory() throws {
        var draft = AutomationDraft()
        draft.name = "盯 PR"
        draft.prompt = "获取我提交的 pr 状态"
        draft.schedule = .every
        draft.everyAmount = 15
        draft.everyUnit = .minutes
        let body = AutomationLogic.updatePayload(draft, keepingSession: "ses_1", tz: "Asia/Shanghai")
        try expectEqual(body?["name"] as? String, "盯 PR")
        try expectNil(body?["directory"])
        try expectNil(body?["sessionID"])
        let trigger = body?["trigger"] as? [String: Any]
        try expectEqual(trigger?["type"] as? String, "every")
        try expectEqual(trigger?["every"] as? String, "15 minutes")
        let action = body?["action"] as? [String: Any]
        try expectEqual(action?["prompt"] as? String, "获取我提交的 pr 状态")
        let to = action?["to"] as? [String: Any]
        try expectEqual(to?["session"] as? String, "ses_1")
    }

    static func createPayloadRejectsEmptyPrompt() throws {
        try expectNil(AutomationLogic.createPayload(AutomationDraft(), directory: "/tmp", sessionID: nil))
        try expect(!AutomationLogic.canSubmit(AutomationDraft()))
        var draft = AutomationDraft()
        draft.prompt = "提醒我"
        try expect(AutomationLogic.canSubmit(draft))
    }

    static func eventDirectoryReadsNestedLocation() throws {
        try expectEqual(ChatLogic.eventDirectory(from: ["directory": "/tmp/bot-a"]), "/tmp/bot-a")
        try expectEqual(
            ChatLogic.eventDirectory(from: ["location": ["directory": "/tmp/bot-b"]]),
            "/tmp/bot-b"
        )
        try expectEqual(
            ChatLogic.eventDirectory(from: ["session": ["location": ["directory": "/tmp/bot-c"]]]),
            "/tmp/bot-c"
        )
        try expectEqual(
            ChatLogic.eventDirectory(from: ["info": ["location": ["directory": "  /tmp/bot-d  "]]]),
            "/tmp/bot-d"
        )
        try expectNil(ChatLogic.eventDirectory(from: ["title": "none"]))
    }
}
