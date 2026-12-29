import Foundation

public struct BotChat: Equatable {
    public var sessions: [OCSession] = []
    public var sessionID: String?
    public var messages: [ChatItem] = []
    public var draftText = ""
    public var draftTools: [ToolItem] = []
    public var isSending = false
    public var showWorking = false
    public var isLoadingHistory = false
    public var composer = ""
    public var draftAttachments: [ChatAttachment] = []
    public var sendingSessionID: String?
    public var pendingForm: OCForm?
    public var prefersNewConversation = false
    public var promptHistory: [String] = []
    public var promptHistoryKey: String?
    public var promptRecall = PromptRecall()

    public init(
        sessions: [OCSession] = [],
        sessionID: String? = nil,
        messages: [ChatItem] = [],
        draftText: String = "",
        draftTools: [ToolItem] = [],
        isSending: Bool = false,
        showWorking: Bool = false,
        isLoadingHistory: Bool = false,
        composer: String = "",
        draftAttachments: [ChatAttachment] = [],
        sendingSessionID: String? = nil,
        pendingForm: OCForm? = nil,
        prefersNewConversation: Bool = false,
        promptHistory: [String] = [],
        promptHistoryKey: String? = nil,
        promptRecall: PromptRecall = PromptRecall()
    ) {
        self.sessions = sessions
        self.sessionID = sessionID
        self.messages = messages
        self.draftText = draftText
        self.draftTools = draftTools
        self.isSending = isSending
        self.showWorking = showWorking
        self.isLoadingHistory = isLoadingHistory
        self.composer = composer
        self.draftAttachments = draftAttachments
        self.sendingSessionID = sendingSessionID
        self.pendingForm = pendingForm
        self.prefersNewConversation = prefersNewConversation
        self.promptHistory = promptHistory
        self.promptHistoryKey = promptHistoryKey
        self.promptRecall = promptRecall
    }
}

public enum ChatLogic {
    public static func visibleMessages(from chat: BotChat) -> [ChatItem] {
        var items = collapseExecutions(chat.messages)
        if chat.isSending {
            let tools = visibleTools(chat.draftTools)
            let waitingOnForm = chat.pendingForm != nil
            let hasDraft = !chat.draftText.isEmpty || !tools.isEmpty || (chat.showWorking && !waitingOnForm)
            if hasDraft {
                items.append(
                    ChatItem(
                        id: "draft",
                        kind: .assistant(text: chat.draftText, tools: tools, thinking: "", incomplete: true)
                    )
                )
            }
        }
        return items
    }

    public static func collapseExecutions(_ items: [ChatItem]) -> [ChatItem] {
        var result: [ChatItem] = []
        var pending: [ChatItem] = []

        func flush() {
            guard !pending.isEmpty else { return }
            var tools: [ToolItem] = []
            var thoughts: [String] = []
            var answers: [ChatItem] = []
            var incomplete = false
            var foldID: String?

            for item in pending {
                guard case .assistant(let text, let rawTools, _, let itemIncomplete) = item.kind else { continue }
                let itemTools = visibleTools(rawTools)
                if itemTools.isEmpty {
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        answers.append(
                            ChatItem(
                                id: item.id,
                                kind: .assistant(text: text, tools: [], thinking: "", incomplete: false),
                                attachments: item.attachments,
                                sentAt: item.sentAt
                            )
                        )
                    }
                    continue
                }
                incomplete = incomplete || itemIncomplete || hasRunningTools(itemTools)
                if foldID == nil { foldID = item.id }
                tools.append(contentsOf: itemTools)
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { thoughts.append(trimmed) }
            }

            var thinking = thoughts.joined(separator: "\n\n")
            var answerText = ""
            if answers.isEmpty, !incomplete, let last = thoughts.last, !last.isEmpty {
                answerText = last
                thinking = thoughts.dropLast().joined(separator: "\n\n")
            }
            if !tools.isEmpty {
                result.append(
                    ChatItem(
                        id: foldID ?? pending[0].id,
                        kind: .assistant(
                            text: answerText,
                            tools: tools,
                            thinking: thinking,
                            incomplete: incomplete && answers.isEmpty
                        ),
                        sentAt: pending.first(where: { $0.sentAt != nil })?.sentAt
                    )
                )
            }
            result.append(contentsOf: answers)
            pending = []
        }

        for item in items {
            if case .assistant = item.kind {
                pending.append(item)
            } else {
                flush()
                result.append(item)
            }
        }
        flush()
        return result
    }

    public static func isFailedToolStatus(_ status: String) -> Bool {
        switch status {
        case "error", "failed": return true
        default: return false
        }
    }

    public static func isRunningToolStatus(_ status: String) -> Bool {
        switch status {
        case "running", "streaming", "pending": return true
        default: return false
        }
    }

    public static func isQuestionTool(_ tool: ToolItem) -> Bool {
        tool.name == "question"
    }

    public static func visibleTools(_ tools: [ToolItem]) -> [ToolItem] {
        tools.filter { !isQuestionTool($0) }
    }

    public static func hasRunningTools(_ tools: [ToolItem]) -> Bool {
        visibleTools(tools).contains { isRunningToolStatus($0.status) }
    }

    public static func executionFailed(_ tools: [ToolItem]) -> Bool {
        !tools.isEmpty && tools.allSatisfy { isFailedToolStatus($0.status) }
    }

    public struct ResumeState: Equatable {
        public var messages: [ChatItem]
        public var draftText: String
        public var draftTools: [ToolItem]
        public var showWorking: Bool

        public init(
            messages: [ChatItem],
            draftText: String,
            draftTools: [ToolItem],
            showWorking: Bool
        ) {
            self.messages = messages
            self.draftText = draftText
            self.draftTools = draftTools
            self.showWorking = showWorking
        }
    }

    public static func looksInFlight(_ messages: [ChatItem]) -> Bool {
        guard let last = messages.last, case .assistant(_, let tools, _, let incomplete) = last.kind else {
            return false
        }
        return incomplete || hasRunningTools(tools)
    }

    public static func resumeSending(from messages: [ChatItem]) -> ResumeState {
        let split = messages.lastIndex { item in
            switch item.kind {
            case .user, .compacted: return true
            default: return false
            }
        }
        let prefixCount = split.map { $0 + 1 } ?? 0
        let trail = messages.dropFirst(prefixCount)
        var tools: [ToolItem] = []
        var lastText = ""
        for item in trail {
            guard case .assistant(let text, let itemTools, _, _) = item.kind else { continue }
            tools.append(contentsOf: itemTools)
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lastText = text
            }
        }
        return ResumeState(
            messages: Array(messages.prefix(prefixCount)),
            draftText: lastText,
            draftTools: tools,
            showWorking: tools.isEmpty && lastText.isEmpty
        )
    }

    public static func sessionBelongs(
        _ session: OCSession,
        toDirectory botPath: String,
        knownIDs: Set<String> = []
    ) -> Bool {
        if knownIDs.contains(session.id) { return true }
        guard let dir = session.location?.directory, !dir.isEmpty else { return false }
        let sessionPath = URL(fileURLWithPath: dir).resolvingSymlinksInPath().path
        let resolvedBot = URL(fileURLWithPath: botPath).resolvingSymlinksInPath().path
        return sessionPath == resolvedBot
    }

    public static func latestSession(
        in list: [OCSession],
        botPath: String,
        knownIDs: [String] = []
    ) -> OCSession? {
        for id in knownIDs {
            if let match = list.first(where: { $0.id == id }) {
                return match
            }
        }
        if let mine = list.first(where: { sessionBelongs($0, toDirectory: botPath) }) {
            return mine
        }
        if list.contains(where: { $0.location?.directory != nil }) {
            return nil
        }
        return list.first
    }

    public static func sessions(
        in list: [OCSession],
        botPath: String,
        knownIDs: [String] = []
    ) -> [OCSession] {
        var seen = Set<String>()
        var result: [OCSession] = []
        for id in knownIDs {
            guard let session = list.first(where: { $0.id == id }), seen.insert(id).inserted else { continue }
            result.append(session)
        }
        for session in list where sessionBelongs(session, toDirectory: botPath) {
            guard seen.insert(session.id).inserted else { continue }
            result.append(session)
        }
        if !result.isEmpty { return result }
        if list.contains(where: { $0.location?.directory != nil }) {
            return []
        }
        return list
    }

    public static let maxAttachmentBytes = 20 * 1024 * 1024
    public static let maxAttachments = 8

    public static func plainText(_ item: ChatItem) -> String {
        switch item.kind {
        case .user(let text):
            return text
        case .assistant(let text, _, let thinking, _):
            return text.isEmpty ? thinking : text
        case .compacted:
            return ""
        }
    }

    public static func previewText(_ item: ChatItem) -> String {
        let text = plainText(item).trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return text }
        if item.attachments.count == 1 { return item.attachments[0].name }
        if item.attachments.count > 1 { return "\(item.attachments.count) 个附件" }
        return ""
    }

    public static func lastPreview(from items: [ChatItem]) -> String? {
        for item in items.reversed() {
            let text = clipPreview(previewText(item))
            if !text.isEmpty { return text }
        }
        return nil
    }

    public static func sessionTitle(text: String, files: [ChatAttachment]) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return files.first?.name ?? ""
    }

    public static func mimeType(forFileName name: String) -> String {
        switch URL(fileURLWithPath: name).pathExtension.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "heic", "heif": return "image/heic"
        case "tif", "tiff": return "image/tiff"
        case "pdf": return "application/pdf"
        case "txt": return "text/plain"
        case "md": return "text/markdown"
        case "json": return "application/json"
        case "csv": return "text/csv"
        case "html", "htm": return "text/html"
        case "zip": return "application/zip"
        default: return "application/octet-stream"
        }
    }

    public static func attachments(from files: [OCRawFile]?) -> [ChatAttachment] {
        guard let files else { return [] }
        return files.compactMap { file in
            let name = file.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (name?.isEmpty == false) ? name! : "附件"
            if let data = file.data?.trimmingCharacters(in: .whitespacesAndNewlines), !data.isEmpty {
                let mime = file.mime?.isEmpty == false ? file.mime! : "application/octet-stream"
                return ChatAttachment(name: displayName, mime: mime, uri: "data:\(mime);base64,\(data)")
            }
            let rawURI = (file.uri ?? file.source?.uri)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let uri = rawURI, !uri.isEmpty {
                let mime = file.mime?.isEmpty == false ? file.mime! : mimeType(forURI: uri, fileName: displayName)
                return ChatAttachment(name: displayName, mime: mime, uri: uri)
            }
            return nil
        }
    }

    public static func attachments(from files: [[String: Any]]?) -> [ChatAttachment] {
        guard let files else { return [] }
        return attachments(from: files.map { raw in
            let source = raw["source"] as? [String: Any]
            return OCRawFile(
                name: raw["name"] as? String,
                mime: raw["mime"] as? String,
                data: raw["data"] as? String,
                uri: raw["uri"] as? String,
                source: OCRawFileSource(uri: source?["uri"] as? String)
            )
        })
    }

    public static func mimeType(forURI uri: String, fileName: String) -> String {
        if uri.hasPrefix("data:"), let slash = uri.firstIndex(of: ":") {
            let rest = uri[uri.index(after: slash)...]
            if let end = rest.firstIndex(where: { $0 == ";" || $0 == "," }) {
                let mime = String(rest[..<end])
                if !mime.isEmpty { return mime }
            }
        }
        if let url = URL(string: uri) {
            let named = url.lastPathComponent
            if !named.isEmpty, named != "/" {
                return mimeType(forFileName: named)
            }
        }
        return mimeType(forFileName: fileName)
    }

    public static func clipPreview(_ text: String) -> String {
        let collapsed = text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !collapsed.isEmpty else { return "" }
        return String(collapsed.prefix(48))
    }

    public static func isPlaceholderTitle(_ title: String?) -> Bool {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty { return true }
        switch trimmed.lowercased() {
        case "新对话", "新会话", "untitled", "new session", "new conversation":
            return true
        default:
            return false
        }
    }

    public static func displayTitle(for session: OCSession) -> String {
        if isPlaceholderTitle(session.title) { return "未命名对话" }
        return session.title!.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func mergingTitles(incoming: [OCSession], existing: [OCSession]) -> [OCSession] {
        let previous = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        return incoming.map { session in
            guard isPlaceholderTitle(session.title),
                  let old = previous[session.id]?.title,
                  !isPlaceholderTitle(old) else { return session }
            var next = session
            next.title = old
            return next
        }
    }

    public static func adoptingTitle(_ sessions: [OCSession], id: String, proposed: String) -> [OCSession] {
        let title = clipPreview(proposed)
        guard !title.isEmpty else { return sessions }
        return sessions.map { session in
            guard session.id == id, isPlaceholderTitle(session.title) else { return session }
            var next = session
            next.title = title
            return next
        }
    }

    public static func eventSessionID(from data: [String: Any]) -> String? {
        if let value = data["sessionID"] as? String, !value.isEmpty { return value }
        if let nested = data["session"] as? [String: Any], let value = nested["id"] as? String, !value.isEmpty {
            return value
        }
        if let nested = data["info"] as? [String: Any], let value = nested["id"] as? String, !value.isEmpty {
            return value
        }
        if let nested = data["form"] as? [String: Any], let value = nested["sessionID"] as? String, !value.isEmpty {
            return value
        }
        return nil
    }

    public static func eventFormID(from data: [String: Any]) -> String? {
        if let value = data["id"] as? String, value.hasPrefix("frm_"), !value.isEmpty { return value }
        if let nested = data["form"] as? [String: Any], let value = nested["id"] as? String, !value.isEmpty {
            return value
        }
        return nil
    }

    public static func sidebarPreview(from chat: BotChat, stored: String?) -> String {
        if chat.pendingForm != nil { return "等待回答" }
        if chat.isSending { return "思考中" }
        let text = stored?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? "还没有消息" : text
    }

    /// Cheap transcript identity for UI skip paths. Avoids hashing tool I/O bodies.
    public static func contentRevision(from chat: BotChat) -> UInt64 {
        var hasher = Hasher()
        hasher.combine(chat.sessionID)
        hasher.combine(chat.isSending)
        hasher.combine(chat.showWorking)
        hasher.combine(chat.isLoadingHistory)
        hasher.combine(chat.pendingForm?.id)
        hasher.combine(chat.draftText)
        hasher.combine(chat.draftTools.count)
        for tool in chat.draftTools {
            combine(tool, into: &hasher)
        }
        hasher.combine(chat.messages.count)
        for item in chat.messages {
            hasher.combine(item.id)
            hasher.combine(item.attachments.count)
            switch item.kind {
            case .user(let text):
                hasher.combine(0)
                hasher.combine(text)
            case .assistant(let text, let tools, let thinking, let incomplete):
                hasher.combine(1)
                hasher.combine(text)
                hasher.combine(thinking.utf8.count)
                hasher.combine(incomplete)
                hasher.combine(tools.count)
                for tool in tools {
                    combine(tool, into: &hasher)
                }
            case .compacted:
                hasher.combine(2)
            }
        }
        return UInt64(bitPattern: Int64(hasher.finalize()))
    }

    private static func combine(_ tool: ToolItem, into hasher: inout Hasher) {
        hasher.combine(tool.id)
        hasher.combine(tool.name)
        hasher.combine(tool.status)
        hasher.combine(tool.detail)
        hasher.combine(tool.input.utf8.count)
        hasher.combine(tool.output.utf8.count)
    }

    public static func eventDirectory(from data: [String: Any]) -> String? {
        if let value = stringPath(data["directory"]), !value.isEmpty { return value }
        if let nested = data["location"] as? [String: Any],
           let value = stringPath(nested["directory"]), !value.isEmpty {
            return value
        }
        if let nested = data["session"] as? [String: Any] {
            if let value = stringPath(nested["directory"]), !value.isEmpty { return value }
            if let location = nested["location"] as? [String: Any],
               let value = stringPath(location["directory"]), !value.isEmpty {
                return value
            }
        }
        if let nested = data["info"] as? [String: Any] {
            if let value = stringPath(nested["directory"]), !value.isEmpty { return value }
            if let location = nested["location"] as? [String: Any],
               let value = stringPath(location["directory"]), !value.isEmpty {
                return value
            }
        }
        return nil
    }

    public static func eventSessionTitle(from data: [String: Any]) -> String? {
        let raw = (data["title"] as? String)
            ?? (data["session"] as? [String: Any]).flatMap { $0["title"] as? String }
            ?? (data["info"] as? [String: Any]).flatMap { $0["title"] as? String }
        let title = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? nil : title
    }

    private static func stringPath(_ value: Any?) -> String? {
        (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func renaming(_ sessions: [OCSession], id: String, title: String) -> [OCSession] {
        sessions.map { session in
            guard session.id == id else { return session }
            var next = session
            next.title = title
            return next
        }
    }

    /// WeChat-style relative time for the contact list: today `HH:mm`, yesterday
    /// `昨天 HH:mm`, earlier this week `星期X`, same year `M月d日`, else `yyyy/M/d`.
    public static func recentTimeLabel(
        _ date: Date,
        now: Date = Date(),
        calendar: Calendar = ChatLogic.recentTimeCalendar
    ) -> String {
        var calendar = calendar
        if calendar.locale?.identifier != "zh_CN" {
            calendar.locale = Locale(identifier: "zh_CN")
        }
        if calendar.isDate(date, inSameDayAs: now) {
            return formatted(date, format: "HH:mm", calendar: calendar)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "昨天 \(formatted(date, format: "HH:mm", calendar: calendar))"
        }
        let dateWeek = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        let nowWeek = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
        if date < now,
           dateWeek.yearForWeekOfYear == nowWeek.yearForWeekOfYear,
           dateWeek.weekOfYear == nowWeek.weekOfYear {
            return formatted(date, format: "EEEE", calendar: calendar)
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return formatted(date, format: "M月d日", calendar: calendar)
        }
        return formatted(date, format: "yyyy/M/d", calendar: calendar)
    }

    /// Hover timestamp next to the copy button: keep the clock, add the date when needed.
    public static func messageTimeLabel(
        _ date: Date,
        now: Date = Date(),
        calendar: Calendar = ChatLogic.recentTimeCalendar
    ) -> String {
        var calendar = calendar
        if calendar.locale?.identifier != "zh_CN" {
            calendar.locale = Locale(identifier: "zh_CN")
        }
        let clock = formatted(date, format: "HH:mm", calendar: calendar)
        if calendar.isDate(date, inSameDayAs: now) {
            return clock
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "昨天 \(clock)"
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return "\(formatted(date, format: "M月d日", calendar: calendar)) \(clock)"
        }
        return "\(formatted(date, format: "yyyy/M/d", calendar: calendar)) \(clock)"
    }

    public static var recentTimeCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        return calendar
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
