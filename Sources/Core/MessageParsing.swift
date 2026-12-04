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
        switch raw.type {
        case "user":
            return ChatItem(
                id: raw.id,
                kind: .user(raw.text ?? ""),
                attachments: ChatLogic.attachments(from: raw.files)
            )
        case "assistant":
            let parts = raw.content ?? []
            let text = parts.compactMap { part -> String? in
                guard part.type == "text" else { return nil }
                return part.text
            }.joined()
            let tools = parts.compactMap { part -> ToolItem? in
                guard part.type == "tool" else { return nil }
                return toolItem(id: part.id ?? UUID().uuidString, name: part.name ?? "tool", state: part.state)
            }
            if text.isEmpty, tools.isEmpty { return nil }
            let incomplete = ChatLogic.hasRunningTools(tools)
            return ChatItem(id: raw.id, kind: .assistant(text: text, tools: tools, thinking: "", incomplete: incomplete))
        default:
            return nil
        }
    }

    public static func chatItem(from raw: [String: Any]) -> ChatItem? {
        if let data = try? JSONSerialization.data(withJSONObject: raw),
           let message = try? JSONDecoder().decode(OCRawMessage.self, from: data) {
            return chatItem(from: message)
        }
        guard let id = raw["id"] as? String, let type = raw["type"] as? String else { return nil }
        switch type {
        case "user":
            return ChatItem(
                id: id,
                kind: .user(raw["text"] as? String ?? ""),
                attachments: ChatLogic.attachments(from: raw["files"] as? [[String: Any]])
            )
        case "assistant":
            let parts = raw["content"] as? [[String: Any]] ?? []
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
            if text.isEmpty, tools.isEmpty { return nil }
            let incomplete = ChatLogic.hasRunningTools(tools)
            return ChatItem(id: id, kind: .assistant(text: text, tools: tools, thinking: "", incomplete: incomplete))
        default:
            return nil
        }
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
