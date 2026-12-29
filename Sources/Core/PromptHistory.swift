import Foundation

public struct PromptRecall: Equatable {
    public var index: Int?
    public var draft: String
    public var shown: String

    public init(index: Int? = nil, draft: String = "", shown: String = "") {
        self.index = index
        self.draft = draft
        self.shown = shown
    }

    public var isBrowsing: Bool { index != nil }
}

public enum PromptHistory {
    public static let maxEntries = 200

    /// ↑/↓ recall prompts when the draft has no line break. A recalled multiline
    /// prompt can still be stepped so Down can restore the earlier draft.
    public static func usesArrowKeys(text: String, browsing: Bool) -> Bool {
        browsing || !text.contains(where: \.isNewline)
    }

    @discardableResult
    public static func record(_ text: String, into entries: inout [String]) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if entries.first == trimmed { return false }
        entries.removeAll { $0 == trimmed }
        entries.insert(trimmed, at: 0)
        if entries.count > maxEntries {
            entries.removeLast(entries.count - maxEntries)
        }
        return true
    }

    public static func decodeStore(_ data: Data) -> [String: [String]] {
        if let keyed = try? JSONDecoder().decode([String: [String]].self, from: data) {
            var result: [String: [String]] = [:]
            for (sessionID, entries) in keyed where !sessionID.isEmpty {
                let cleaned = uniqued(entries)
                if !cleaned.isEmpty { result[sessionID] = cleaned }
            }
            return result
        }
        return [:]
    }

    public static func uniqued(_ entries: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in entries {
            let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
            if result.count == maxEntries { break }
        }
        return result
    }

    public static func seed(from messages: [ChatItem]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in messages.reversed() {
            guard case .user(let text) = item.kind else { continue }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
            if result.count == maxEntries { break }
        }
        return result
    }

    public static func step(
        up: Bool,
        composer: String,
        entries: [String],
        recall: PromptRecall
    ) -> (text: String, recall: PromptRecall)? {
        guard !entries.isEmpty else { return nil }
        if up {
            let next = (recall.index ?? -1) + 1
            guard next < entries.count else { return nil }
            let draft = recall.index == nil ? composer : recall.draft
            let text = entries[next]
            return (text, PromptRecall(index: next, draft: draft, shown: text))
        }
        guard let index = recall.index else { return nil }
        if index == 0 {
            return (recall.draft, PromptRecall())
        }
        let next = index - 1
        let text = entries[next]
        return (text, PromptRecall(index: next, draft: recall.draft, shown: text))
    }

    /// `nil` means the arrow should move the caret. Same text with browsing
    /// still true means the walk hit an end and the key was consumed.
    public static func applyArrow(
        up: Bool,
        composer: String,
        entries: [String],
        recall: PromptRecall
    ) -> (text: String, recall: PromptRecall)? {
        guard usesArrowKeys(text: composer, browsing: recall.isBrowsing) else { return nil }
        if let stepped = step(up: up, composer: composer, entries: entries, recall: recall) {
            return stepped
        }
        return recall.isBrowsing ? (composer, recall) : nil
    }

    public static func noteComposerChange(_ text: String, recall: inout PromptRecall) {
        guard recall.isBrowsing, text != recall.shown else { return }
        recall = PromptRecall()
    }
}
