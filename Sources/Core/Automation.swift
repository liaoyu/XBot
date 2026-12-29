import Foundation

public enum AutomationLogic {
    public static func automations(fromJSON data: Data) -> [OCAutomation] {
        let root = JSONValue.object(data) ?? [:]
        let rows = root["data"] as? [[String: Any]] ?? []
        return rows.compactMap(automation(from:))
    }

    public static func automation(from raw: [String: Any]) -> OCAutomation? {
        let nested = raw["data"] as? [String: Any] ?? raw
        let id = JSONValue.string(nested, "id")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = JSONValue.string(nested, "name")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let directory = JSONValue.string(nested, "directory")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !id.isEmpty, !name.isEmpty else { return nil }
        guard let triggerRaw = nested["trigger"] as? [String: Any],
              let trigger = trigger(from: triggerRaw),
              let actionRaw = nested["action"] as? [String: Any],
              let action = action(from: actionRaw) else {
            return nil
        }
        let statusRaw = JSONValue.string(nested, "status") ?? "active"
        return OCAutomation(
            id: id,
            name: name,
            sessionID: JSONValue.string(nested, "sessionID"),
            directory: directory,
            status: OCAutomationStatus(rawValue: statusRaw) ?? .active,
            trigger: trigger,
            action: action,
            tz: JSONValue.string(nested, "tz") ?? "",
            runCount: Int(JSONValue.number(nested["runCount"]) ?? 0),
            nextDueAt: JSONValue.date(nested["nextDueAt"]),
            lastRunAt: JSONValue.date(nested["lastRunAt"]),
            lastOutcome: JSONValue.string(nested, "lastOutcome").flatMap(OCAutomationOutcome.init(rawValue:)),
            lastOutput: JSONValue.string(nested, "lastOutput"),
            running: nested["running"] as? Bool ?? false,
            expiresAt: JSONValue.date(nested["expires"])
        )
    }

    public static func trigger(from raw: [String: Any]) -> OCAutomationTrigger? {
        switch JSONValue.string(raw, "type") {
        case "at":
            let value = JSONValue.string(raw, "at")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !value.isEmpty else { return nil }
            return .at(value)
        case "every":
            let value = JSONValue.string(raw, "every")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !value.isEmpty else { return nil }
            return .every(value)
        case "cron":
            let value = JSONValue.string(raw, "cron")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !value.isEmpty else { return nil }
            return .cron(value)
        case "event":
            let server = JSONValue.string(raw, "server")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = JSONValue.string(raw, "event")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !server.isEmpty, !name.isEmpty else { return nil }
            return .event(server: server, name: name)
        default:
            return nil
        }
    }

    public static func action(from raw: [String: Any]) -> OCAutomationAction? {
        switch JSONValue.string(raw, "type") {
        case "prompt":
            let prompt = JSONValue.string(raw, "prompt")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !prompt.isEmpty else { return nil }
            let to = raw["to"] as? [String: Any]
            return .prompt(prompt, sessionID: JSONValue.string(to ?? [:], "session"))
        case "code":
            let code = JSONValue.string(raw, "code") ?? ""
            guard !code.isEmpty else { return nil }
            return .code(code)
        case "shell":
            let command = JSONValue.string(raw, "command")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !command.isEmpty else { return nil }
            return .shell(command)
        default:
            return nil
        }
    }

    public static func boundSessionIDs(_ items: [OCAutomation]) -> Set<String> {
        var ids = Set<String>()
        for item in items where item.status != .done {
            if let sessionID = item.sessionID, !sessionID.isEmpty {
                ids.insert(sessionID)
            }
            if case .prompt(_, let sessionID) = item.action, let sessionID, !sessionID.isEmpty {
                ids.insert(sessionID)
            }
        }
        return ids
    }

    public static func belongs(_ automation: OCAutomation, toDirectory botPath: String) -> Bool {
        guard !automation.directory.isEmpty, !botPath.isEmpty else { return false }
        let left = URL(fileURLWithPath: automation.directory).resolvingSymlinksInPath().path
        let right = URL(fileURLWithPath: botPath).resolvingSymlinksInPath().path
        return left == right
    }

    public static func sorted(_ items: [OCAutomation], now: Date = Date()) -> [OCAutomation] {
        items.sorted { left, right in
            let leftRank = rank(left)
            let rightRank = rank(right)
            if leftRank != rightRank { return leftRank < rightRank }
            let leftDue = left.nextDueAt ?? .distantFuture
            let rightDue = right.nextDueAt ?? .distantFuture
            if leftDue != rightDue { return leftDue < rightDue }
            return left.name.localizedStandardCompare(right.name) == .orderedAscending
        }
    }

    public static func triggerSummary(_ trigger: OCAutomationTrigger) -> String {
        switch trigger {
        case .at(let value):
            return relativeAt(value)
        case .every(let value):
            return everyLabel(value)
        case .cron(let value):
            return cronLabel(value)
        case .event(let server, let name):
            return "\(server) · \(name)"
        }
    }

    public static func statusLabel(_ item: OCAutomation) -> String {
        if item.running { return "运行中" }
        switch item.status {
        case .active: return "进行中"
        case .paused: return "已暂停"
        case .done: return "已结束"
        }
    }

    public static func outcomeLabel(_ outcome: OCAutomationOutcome?) -> String? {
        switch outcome {
        case .fired: return "已执行"
        case .late: return "延迟执行"
        case .skipped: return "已跳过"
        case .disabled: return "已停用"
        case .failed: return "失败"
        case .expired: return "已到期"
        case nil: return nil
        }
    }

    public static func nextDueLabel(
        _ date: Date?,
        now: Date = Date(),
        calendar: Calendar = ChatLogic.recentTimeCalendar
    ) -> String? {
        guard let date else { return nil }
        var calendar = calendar
        if calendar.locale?.identifier != "zh_CN" {
            calendar.locale = Locale(identifier: "zh_CN")
        }
        if date <= now { return "已到期" }
        let time = formatted(date, format: "HH:mm", calendar: calendar)
        if calendar.isDate(date, inSameDayAs: now) {
            return "今天 \(time)"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return "明天 \(time)"
        }
        let dateWeek = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        let nowWeek = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
        if dateWeek.yearForWeekOfYear == nowWeek.yearForWeekOfYear,
           dateWeek.weekOfYear == nowWeek.weekOfYear {
            return "\(formatted(date, format: "EEEE", calendar: calendar)) \(time)"
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return "\(formatted(date, format: "M月d日", calendar: calendar)) \(time)"
        }
        return "\(formatted(date, format: "yyyy/M/d", calendar: calendar)) \(time)"
    }

    public static func createPayload(
        _ draft: AutomationDraft,
        directory: String,
        sessionID: String?,
        tz: String = TimeZone.current.identifier
    ) -> [String: Any]? {
        guard let name = resolvedName(draft), let trigger = triggerPayload(draft, tz: tz) else { return nil }
        let prompt = draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        var action: [String: Any] = [
            "type": "prompt",
            "prompt": prompt,
        ]
        var body: [String: Any] = [
            "name": name,
            "directory": directory,
            "trigger": trigger,
        ]
        if let sessionID, !sessionID.isEmpty {
            action["to"] = ["session": sessionID]
            body["sessionID"] = sessionID
        }
        body["action"] = action
        return body
    }

    public static func updatePayload(
        _ draft: AutomationDraft,
        keepingSession sessionID: String?,
        tz: String = TimeZone.current.identifier
    ) -> [String: Any]? {
        guard let name = resolvedName(draft), let trigger = triggerPayload(draft, tz: tz) else { return nil }
        var action: [String: Any] = [
            "type": "prompt",
            "prompt": draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines),
        ]
        if let sessionID, !sessionID.isEmpty {
            action["to"] = ["session": sessionID]
        }
        return [
            "name": name,
            "trigger": trigger,
            "action": action,
        ]
    }

    public static func draft(from item: OCAutomation) -> AutomationDraft {
        var draft = AutomationDraft()
        draft.name = item.name
        if case .prompt(let prompt, _) = item.action {
            draft.prompt = prompt
        }
        applyTrigger(item.trigger, nextDueAt: item.nextDueAt, to: &draft)
        draft.bindCurrentSession = false
        return draft
    }

    public static func boundSessionID(_ item: OCAutomation) -> String? {
        if case .prompt(_, let sessionID) = item.action, let sessionID, !sessionID.isEmpty {
            return sessionID
        }
        if let sessionID = item.sessionID, !sessionID.isEmpty {
            return sessionID
        }
        return nil
    }

    public static func isBound(_ item: OCAutomation, toSession sessionID: String) -> Bool {
        guard !sessionID.isEmpty else { return false }
        if item.sessionID == sessionID { return true }
        if case .prompt(_, let bound) = item.action, bound == sessionID { return true }
        return false
    }

    public static func automations(_ items: [OCAutomation], boundTo sessionIDs: Set<String>) -> [OCAutomation] {
        guard !sessionIDs.isEmpty else { return [] }
        return items.filter { item in
            sessionIDs.contains { isBound(item, toSession: $0) }
        }
    }

    public static func canSubmit(_ draft: AutomationDraft) -> Bool {
        !draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && triggerPayload(draft, tz: "UTC") != nil
    }

    private static func triggerPayload(_ draft: AutomationDraft, tz: String) -> [String: Any]? {
        switch draft.schedule {
        case .once:
            return [
                "type": "at",
                "at": wallClock(draft.at),
                "tz": tz,
            ]
        case .daily:
            return [
                "type": "cron",
                "cron": "\(draft.minute) \(draft.hour) * * *",
                "tz": tz,
            ]
        case .weekdays:
            return [
                "type": "cron",
                "cron": "\(draft.minute) \(draft.hour) * * 1-5",
                "tz": tz,
            ]
        case .every:
            let amount = max(draft.everyAmount, 1)
            return [
                "type": "every",
                "every": "\(amount) \(draft.everyUnit.rawValue)",
                "tz": tz,
            ]
        case .cron:
            let expression = draft.cron.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !expression.isEmpty else { return nil }
            return [
                "type": "cron",
                "cron": expression,
                "tz": tz,
            ]
        }
    }

    private static func resolvedName(_ draft: AutomationDraft) -> String? {
        let prompt = draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return nil }
        var name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            name = ChatLogic.clipPreview(prompt)
        }
        return name.isEmpty ? nil : name
    }

    private static func applyTrigger(
        _ trigger: OCAutomationTrigger,
        nextDueAt: Date?,
        to draft: inout AutomationDraft
    ) {
        switch trigger {
        case .every(let value):
            if let parsed = parseEvery(value) {
                draft.schedule = .every
                draft.everyAmount = parsed.amount
                draft.everyUnit = parsed.unit
                return
            }
        case .cron(let value):
            if let parsed = parseSimpleCron(value) {
                draft.schedule = parsed.schedule
                draft.hour = parsed.hour
                draft.minute = parsed.minute
                return
            }
            draft.schedule = .cron
            draft.cron = value
            return
        case .at(let value):
            draft.schedule = .once
            draft.at = parseAt(value) ?? nextDueAt ?? Date().addingTimeInterval(3600)
            return
        case .event:
            break
        }
        if let nextDueAt {
            draft.schedule = .once
            draft.at = nextDueAt
        }
    }

    private static func parseEvery(_ value: String) -> (amount: Int, unit: AutomationEveryUnit)? {
        let parts = value.split(separator: " ")
        guard parts.count >= 2, let amount = Int(parts[0]), amount > 0 else { return nil }
        switch parts[1] {
        case "minute", "minutes":
            return (min(amount, 999), .minutes)
        case "hour", "hours":
            return (min(amount, 999), .hours)
        case "day", "days":
            return (min(amount, 999), .days)
        default:
            return nil
        }
    }

    private static func parseSimpleCron(_ value: String) -> (schedule: AutomationSchedule, hour: Int, minute: Int)? {
        let parts = value.split(separator: " ").map(String.init)
        guard parts.count == 5,
              let minute = Int(parts[0]),
              let hour = Int(parts[1]),
              (0...59).contains(minute),
              (0...23).contains(hour) else {
            return nil
        }
        switch (parts[2], parts[3], parts[4]) {
        case ("*", "*", "*"):
            return (.daily, hour, minute)
        case ("*", "*", "1-5"):
            return (.weekdays, hour, minute)
        default:
            return nil
        }
    }

    private static func parseAt(_ value: String) -> Date? {
        if value.hasPrefix("in ") {
            let rest = String(value.dropFirst(3))
            let parts = rest.split(separator: " ")
            if parts.count >= 2, let amount = Int(parts[0]) {
                switch parts[1] {
                case "minute", "minutes":
                    return Date().addingTimeInterval(Double(amount) * 60)
                case "hour", "hours":
                    return Date().addingTimeInterval(Double(amount) * 3600)
                case "day", "days":
                    return Date().addingTimeInterval(Double(amount) * 86_400)
                default:
                    break
                }
            }
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        for format in ["yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) {
                return date
            }
        }
        return ISO8601DateFormatter().date(from: value)
    }

    private static func wallClock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter.string(from: date)
    }

    private static func relativeAt(_ value: String) -> String {
        if value.hasPrefix("in ") {
            let rest = String(value.dropFirst(3))
            let parts = rest.split(separator: " ")
            if parts.count >= 2, let amount = Int(parts[0]) {
                switch parts[1] {
                case "minute", "minutes":
                    return "\(amount) 分钟后"
                case "hour", "hours":
                    return "\(amount) 小时后"
                case "day", "days":
                    return "\(amount) 天后"
                default:
                    break
                }
            }
            return "\(rest)后"
        }
        if let time = value.split(separator: "T").last, time.count >= 5 {
            return "\(String(time.prefix(5))) 一次"
        }
        return value
    }

    private static func everyLabel(_ value: String) -> String {
        let parts = value.split(separator: " ")
        guard parts.count >= 2, let amount = Int(parts[0]) else { return "每隔 \(value)" }
        switch parts[1] {
        case "minute", "minutes":
            return amount == 1 ? "每分钟" : "每隔 \(amount) 分钟"
        case "hour", "hours":
            return amount == 1 ? "每小时" : "每隔 \(amount) 小时"
        case "day", "days":
            return amount == 1 ? "每天" : "每隔 \(amount) 天"
        default:
            return "每隔 \(value)"
        }
    }

    private static func cronLabel(_ value: String) -> String {
        let parts = value.split(separator: " ").map(String.init)
        guard parts.count == 5,
              let minute = Int(parts[0]),
              let hour = Int(parts[1]),
              (0...59).contains(minute),
              (0...23).contains(hour) else {
            return value
        }
        let time = String(format: "%02d:%02d", hour, minute)
        switch (parts[2], parts[3], parts[4]) {
        case ("*", "*", "*"):
            return "每天 \(time)"
        case ("*", "*", "1-5"):
            return "工作日 \(time)"
        default:
            return value
        }
    }

    private static func rank(_ item: OCAutomation) -> Int {
        if item.running { return 0 }
        switch item.status {
        case .active: return 1
        case .paused: return 2
        case .done: return 3
        }
    }

    private static func formatted(_ date: Date, format: String, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}
