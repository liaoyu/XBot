import Foundation
import XBotCore

enum PromptHistoryTests {
    static func usesArrowKeysWithoutNewlineUnlessBrowsing() throws {
        try expect(PromptHistory.usesArrowKeys(text: "hello", browsing: false))
        try expect(PromptHistory.usesArrowKeys(text: "", browsing: false))
        try expect(!PromptHistory.usesArrowKeys(text: "hello\nworld", browsing: false))
        try expect(!PromptHistory.usesArrowKeys(text: "hello\rworld", browsing: false))
        try expect(PromptHistory.usesArrowKeys(text: "hello\nworld", browsing: true))
    }

    static func recordsNewestFirstAndMovesDuplicates() throws {
        var entries: [String] = []
        try expect(PromptHistory.record("  first  ", into: &entries))
        try expect(PromptHistory.record("second", into: &entries))
        try expectEqual(entries, ["second", "first"])
        try expect(!PromptHistory.record("second", into: &entries))
        try expect(PromptHistory.record("first", into: &entries))
        try expectEqual(entries, ["first", "second"])
        try expect(!PromptHistory.record("   ", into: &entries))
    }

    static func recordCapsAtMaxEntries() throws {
        var entries = (0..<PromptHistory.maxEntries).map { "p\($0)" }
        try expect(PromptHistory.record("newest", into: &entries))
        try expectEqual(entries.count, PromptHistory.maxEntries)
        try expectEqual(entries.first, "newest")
        try expectEqual(entries.last, "p\(PromptHistory.maxEntries - 2)")
    }

    static func seedUsesNewestUserMessages() throws {
        let items = [
            ChatItem(id: "u1", kind: .user("old")),
            ChatItem(id: "a1", kind: .assistant(text: "ok", tools: [], thinking: "", incomplete: false)),
            ChatItem(id: "u2", kind: .user("  new  ")),
            ChatItem(id: "u3", kind: .user("new")),
            ChatItem(id: "u4", kind: .user("   ")),
        ]
        try expectEqual(PromptHistory.seed(from: items), ["new", "old"])
    }

    static func stepSavesDraftThenRestoresIt() throws {
        let entries = ["newest", "older"]
        let first = PromptHistory.step(
            up: true,
            composer: "draft",
            entries: entries,
            recall: PromptRecall()
        )
        try expectEqual(first?.text, "newest")
        try expectEqual(first?.recall.index, 0)
        try expectEqual(first?.recall.draft, "draft")

        let older = PromptHistory.step(
            up: true,
            composer: first!.text,
            entries: entries,
            recall: first!.recall
        )
        try expectEqual(older?.text, "older")
        try expectEqual(older?.recall.index, 1)
        try expectEqual(older?.recall.draft, "draft")

        try expectNil(PromptHistory.step(
            up: true,
            composer: older!.text,
            entries: entries,
            recall: older!.recall
        ))

        let back = PromptHistory.step(
            up: false,
            composer: older!.text,
            entries: entries,
            recall: older!.recall
        )
        try expectEqual(back?.text, "newest")
        try expectEqual(back?.recall.index, 0)

        let restored = PromptHistory.step(
            up: false,
            composer: back!.text,
            entries: entries,
            recall: back!.recall
        )
        try expectEqual(restored?.text, "draft")
        try expectNil(restored?.recall.index)

        try expectNil(PromptHistory.step(
            up: false,
            composer: "draft",
            entries: entries,
            recall: PromptRecall()
        ))
        try expectNil(PromptHistory.step(
            up: true,
            composer: "draft",
            entries: [],
            recall: PromptRecall()
        ))
    }

    static func editingRecalledTextEndsWalk() throws {
        var recall = PromptRecall(index: 0, draft: "draft", shown: "newest")
        PromptHistory.noteComposerChange("newest", recall: &recall)
        try expectEqual(recall.index, 0)
        PromptHistory.noteComposerChange("newest edited", recall: &recall)
        try expectNil(recall.index)
        try expectEqual(recall.draft, "")
    }

    static func applyArrowLeavesCaretWhenNotBrowsingDown() throws {
        let entries = ["newest", "older"]
        try expectNil(PromptHistory.applyArrow(
            up: false,
            composer: "draft",
            entries: entries,
            recall: PromptRecall()
        ))
        try expectNil(PromptHistory.applyArrow(
            up: true,
            composer: "hello\nworld",
            entries: entries,
            recall: PromptRecall()
        ))
        try expectNil(PromptHistory.applyArrow(
            up: true,
            composer: "draft",
            entries: [],
            recall: PromptRecall()
        ))
    }

    static func decodeStoreReadsKeyedHistory() throws {
        let json = """
        {"ses_1":["newest","older"],"ses_2":["other"]}
        """.data(using: .utf8)!
        let store = PromptHistory.decodeStore(json)
        try expectEqual(store["ses_1"], ["newest", "older"])
        try expectEqual(store["ses_2"], ["other"])
    }

    static func decodeStoreIgnoresLegacyArray() throws {
        let json = #"["shared","prompts"]"#.data(using: .utf8)!
        try expectEqual(PromptHistory.decodeStore(json).count, 0)
    }

    static func uniquedDropsBlanksAndDuplicates() throws {
        try expectEqual(PromptHistory.uniqued([" a ", "a", "", "b"]), ["a", "b"])
    }

    static func applyArrowConsumesKeyAtHistoryEnd() throws {
        let entries = ["newest"]
        let first = PromptHistory.applyArrow(
            up: true,
            composer: "draft",
            entries: entries,
            recall: PromptRecall()
        )
        try expectEqual(first?.text, "newest")
        try expectEqual(first?.recall.index, 0)

        let stuck = PromptHistory.applyArrow(
            up: true,
            composer: first!.text,
            entries: entries,
            recall: first!.recall
        )
        try expectEqual(stuck?.text, "newest")
        try expectEqual(stuck?.recall.index, 0)
    }
}
