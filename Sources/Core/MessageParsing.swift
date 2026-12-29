import Foundation

public enum MessageParsing {
    public static func model(from raw: [String: Any]) -> OCModel? {
        let enabled = raw["enabled"] as? Bool ?? true
        guard enabled else { return nil }
        if let status = raw["status"] as? String, status == "deprecated" {
            return nil
        }
        if let type = raw["type"] as? String, type != "chat" {
            return nil
        }
        let modelID = (raw["modelID"] as? String) ?? (raw["id"] as? String)
        let providerID = raw["providerID"] as? String
        guard let modelID, let providerID, !modelID.isEmpty, !providerID.isEmpty else {
            return nil
        }
        let name = (raw["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return OCModel(
            providerID: providerID,
            modelID: modelID,
            name: (name?.isEmpty == false ? name! : modelID)
        )
    }

    public static func chatItem(from raw: OCRawMessage) -> ChatItem? {
        chatItems(from: raw).first
    }

    public static func chatItems(from raw: OCRawMessage) -> [ChatItem] {
        switch raw.type {
        case "user":
            return [
                ChatItem(
                    id: raw.id,
                    kind: .user(userText(raw.text, parts: raw.content ?? [])),
                    attachments: ChatLogic.attachments(from: raw.files),
                    sentAt: raw.time?.createdDate
                )
            ]
        case "compaction":
            return [ChatItem(id: raw.id, kind: .compacted, sentAt: raw.time?.createdDate)]
        case "assistant":
            return assistantItems(id: raw.id, parts: raw.content ?? [], sentAt: raw.time?.createdDate)
        default:
            return []
        }
    }

    public static func chatItem(from raw: [String: Any]) -> ChatItem? {
        chatItems(from: raw).first
    }

    public static func chatItems(from raw: [String: Any]) -> [ChatItem] {
        let raw = flatten(raw)
        if let data = try? JSONSerialization.data(withJSONObject: raw),
           let message = try? JSONDecoder().decode(OCRawMessage.self, from: data) {
            return chatItems(from: message)
        }
        guard let id = raw["id"] as? String else { return [] }
        let type = (raw["type"] as? String) ?? (raw["role"] as? String) ?? ""
        let sentAt = sentAt(from: raw)
        switch type {
        case "user":
            let parts = raw["content"] as? [[String: Any]] ?? raw["parts"] as? [[String: Any]] ?? []
            return [
                ChatItem(
                    id: id,
                    kind: .user(userText(raw["text"] as? String, parts: parts)),
                    attachments: ChatLogic.attachments(from: raw["files"] as? [[String: Any]]),
                    sentAt: sentAt
                )
            ]
        case "compaction":
            return [ChatItem(id: id, kind: .compacted, sentAt: sentAt)]
        case "assistant":
            let parts = raw["content"] as? [[String: Any]] ?? raw["parts"] as? [[String: Any]] ?? []
            return assistantItems(id: id, parts: parts, sentAt: sentAt)
        default:
            return []
        }
    }

    public static func chatItems(fromJSON data: Data) -> [ChatItem] {
        messagePage(fromJSON: data).rows.flatMap(chatItems(from:))
    }

    public static func messagePage(fromJSON data: Data) -> MessagePage {
        let json = try? JSONSerialization.jsonObject(with: data)
        if let root = json as? [String: Any] {
            let rows = root["data"] as? [[String: Any]] ?? []
            return MessagePage(rows: rows, nextCursor: nextCursor(from: root["cursor"]))
        }
        if let rows = json as? [[String: Any]] {
            return MessagePage(rows: rows)
        }
        return MessagePage()
    }

    public static func messageID(from raw: [String: Any]) -> String? {
        if let id = raw["id"] as? String, !id.isEmpty { return id }
        if let info = raw["info"] as? [String: Any], let id = info["id"] as? String, !id.isEmpty {
            return id
        }
        return nil
    }

    public static func appendingUniqueNewestFirst(
        _ existing: [[String: Any]],
        page: [[String: Any]]
    ) -> (rows: [[String: Any]], added: Int) {
        var seen = Set(existing.compactMap(messageID(from:)))
        var rows = existing
        var added = 0
        for row in page {
            guard let id = messageID(from: row), seen.insert(id).inserted else { continue }
            rows.append(row)
            added += 1
        }
        return (rows, added)
    }

    public static func chronologicalChatItems(fromNewestFirst rows: [[String: Any]]) -> [ChatItem] {
        rows.reversed().flatMap(chatItems(from:))
    }

    private static func nextCursor(from raw: Any?) -> String? {
        if let value = raw as? String, !value.isEmpty { return value }
        if let object = raw as? [String: Any] {
            let value = JSONValue.string(object, "next")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? nil : value
        }
        return nil
    }

    private static func userText(_ text: String?, parts: [OCContentPart]) -> String {
        let direct = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !direct.isEmpty { return text ?? "" }
        return parts.compactMap { part -> String? in
            guard part.type == "text" else { return nil }
            return part.text
        }.joined()
    }

    private static func userText(_ text: String?, parts: [[String: Any]]) -> String {
        let direct = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !direct.isEmpty { return text ?? "" }
        return parts.compactMap { part -> String? in
            guard (part["type"] as? String) == "text" else { return nil }
            return part["text"] as? String
        }.joined()
    }

    public static func sentAt(from raw: [String: Any]) -> Date? {
        if let time = raw["time"] as? [String: Any] {
            return JSONValue.date(time["created"])
                ?? JSONValue.date(time["completed"])
                ?? JSONValue.date(time["updated"])
        }
        return JSONValue.date(raw["created"])
            ?? JSONValue.date(raw["createdAt"])
            ?? JSONValue.date(raw["timestamp"])
    }

    private static func assistantItems(id: String, parts: [OCContentPart], sentAt: Date? = nil) -> [ChatItem] {
        let text = parts.compactMap { part -> String? in
            guard part.type == "text" else { return nil }
            return part.text
        }.joined()
        let tools = parts.compactMap { part -> ToolItem? in
            guard part.type == "tool" else { return nil }
            return toolItem(id: part.id ?? UUID().uuidString, name: part.name ?? "tool", state: part.state)
        }
        let compacted = parts.contains { $0.type == "compaction" }
        var items: [ChatItem] = []
        if !text.isEmpty || !tools.isEmpty {
            items.append(
                ChatItem(
                    id: id,
                    kind: .assistant(
                        text: text,
                        tools: tools,
                        thinking: "",
                        incomplete: ChatLogic.hasRunningTools(tools)
                    ),
                    sentAt: sentAt
                )
            )
        }
        if compacted {
            items.append(ChatItem(id: "\(id)-compacted", kind: .compacted, sentAt: sentAt))
        }
        return items
    }

    private static func assistantItems(id: String, parts: [[String: Any]], sentAt: Date? = nil) -> [ChatItem] {
        let text = parts.compactMap { part -> String? in
            guard (part["type"] as? String) == "text" else { return nil }
            return part["text"] as? String
        }.joined()
        let tools = parts.compactMap { part -> ToolItem? in
            guard (part["type"] as? String) == "tool" else { return nil }
            return toolItem(
                id: (part["id"] as? String) ?? UUID().uuidString,
                name: (part["name"] as? String) ?? "tool",
                state: part["state"] as? [String: Any]
            )
        }
        let compacted = parts.contains { ($0["type"] as? String) == "compaction" }
        var items: [ChatItem] = []
        if !text.isEmpty || !tools.isEmpty {
            items.append(
                ChatItem(
                    id: id,
                    kind: .assistant(
                        text: text,
                        tools: tools,
                        thinking: "",
                        incomplete: ChatLogic.hasRunningTools(tools)
                    ),
                    sentAt: sentAt
                )
            )
        }
        if compacted {
            items.append(ChatItem(id: "\(id)-compacted", kind: .compacted, sentAt: sentAt))
        }
        return items
    }

    private static func flatten(_ raw: [String: Any]) -> [String: Any] {
        var result = raw
        if let info = raw["info"] as? [String: Any] {
            for (key, value) in info where result[key] == nil {
                result[key] = value
            }
        }
        if result["content"] == nil, let parts = raw["parts"] {
            result["content"] = parts
        }
        if result["type"] == nil {
            result["type"] = (result["role"] as? String) ?? (raw["role"] as? String)
        }
        if result["id"] == nil, let info = raw["info"] as? [String: Any] {
            result["id"] = info["id"]
        }
        return result
    }

    public static func toolItem(id: String, name: String, state: OCToolState?) -> ToolItem {
        toolItem(
            id: id,
            name: name,
            status: state?.status ?? "completed",
            command: state?.input?.command,
            path: state?.input?.path,
            pattern: state?.input?.pattern,
            description: state?.input?.description,
            title: state?.title,
            output: state?.output
        )
    }

    public static func toolItem(id: String, name: String, state: [String: Any]?) -> ToolItem {
        let input = state?["input"] as? [String: Any]
        return toolItem(
            id: id,
            name: name,
            status: state?["status"] as? String ?? "completed",
            command: input?["command"] as? String,
            path: input?["path"] as? String,
            pattern: input?["pattern"] as? String,
            description: input?["description"] as? String,
            title: state?["title"] as? String,
            output: state?["output"] as? String
        )
    }

    public static func summarizeTool(
        command: String?,
        path: String?,
        pattern: String?,
        description: String?,
        title: String?,
        output: String?,
        name: String
    ) -> String {
        if let command, !command.isEmpty { return command }
        let pathText = path?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let patternText = pattern?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !pathText.isEmpty, !patternText.isEmpty { return "\(patternText)  \(pathText)" }
        if !pathText.isEmpty { return pathText }
        if !patternText.isEmpty { return patternText }
        if let description, !description.isEmpty { return description }
        if let title, !title.isEmpty { return title }
        if let output, !output.isEmpty { return output }
        return name
    }

    public static func toolInput(
        command: String?,
        path: String?,
        pattern: String?,
        description: String?
    ) -> String {
        if let command, !command.isEmpty { return command }
        let pathText = path?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let patternText = pattern?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !pathText.isEmpty, !patternText.isEmpty { return "\(patternText)\n\(pathText)" }
        if !pathText.isEmpty { return pathText }
        if !patternText.isEmpty { return patternText }
        if let description, !description.isEmpty { return description }
        return ""
    }

    private static func toolItem(
        id: String,
        name: String,
        status: String,
        command: String?,
        path: String?,
        pattern: String?,
        description: String?,
        title: String?,
        output: String?
    ) -> ToolItem {
        let summary = summarizeTool(
            command: command,
            path: path,
            pattern: pattern,
            description: description,
            title: title,
            output: output,
            name: name
        )
        return ToolItem(
            id: id,
            name: name,
            status: status,
            detail: clip(summary),
            input: toolInput(command: command, path: path, pattern: pattern, description: description),
            output: output ?? ""
        )
    }

    public static func clip(_ text: String) -> String {
        let collapsed = text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(collapsed.prefix(80))
    }
}
