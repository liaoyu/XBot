import XBotCore

enum MarkdownTests {
    static func parsesGFMTableWithIntro() throws {
        let source = """
        示例仓库 demo/web-app 当前开着 **13** 个 PR:

        | PR | 标题 | 分支 | 打开时间 |
        | --- | --- | --- | --- |
        | [#3955](https://example.com/3955) | 支持预约压测 | feat/load-test | 2026-12-01 |
        | [#3954](https://example.com/3954) | 支持上下行比例配置 | TASK-25271 | 2026-12-01 |
        """
        let blocks = Markdown.parse(source)
        try expectEqual(blocks.count, 2)
        guard case .paragraph(let intro) = blocks[0].kind else {
            throw TestFailure(description: "expected paragraph")
        }
        try expect(intro.contains("**13**"))
        guard case .table(let headers, let rows) = blocks[1].kind else {
            throw TestFailure(description: "expected table")
        }
        try expectEqual(headers, ["PR", "标题", "分支", "打开时间"])
        try expectEqual(rows.count, 2)
        try expectEqual(rows[0][0], "[#3955](https://example.com/3955)")
        try expectEqual(rows[0][1], "支持预约压测")
    }

    static func parsesFencedCodeAndList() throws {
        let source = """
        先看这段:

        ```swift
        let n = 1
        ```

        - one
        - two

        1. first
        2. second
        """
        let blocks = Markdown.parse(source)
        try expectEqual(blocks.count, 4)
        guard case .code(let language, let code) = blocks[1].kind else {
            throw TestFailure(description: "expected code")
        }
        try expectEqual(language, "swift")
        try expectEqual(code, "let n = 1")
        guard case .list(let unordered, let bullets) = blocks[2].kind else {
            throw TestFailure(description: "expected bullets")
        }
        try expect(!unordered)
        try expectEqual(bullets, ["one", "two"])
        guard case .list(let ordered, let numbers) = blocks[3].kind else {
            throw TestFailure(description: "expected numbered list")
        }
        try expect(ordered)
        try expectEqual(numbers, ["first", "second"])
    }

    static func ignoresIncompleteTableWithoutSeparator() throws {
        let source = "| PR | 标题 |\n| #1 | hello |"
        let blocks = Markdown.parse(source)
        try expectEqual(blocks.count, 1)
        guard case .paragraph = blocks[0].kind else {
            throw TestFailure(description: "expected paragraph fallback")
        }
    }

    static func plainTextKeepsHashLinks() throws {
        try expectEqual(Markdown.plainText("[#3955](https://x)"), "#3955")
        try expectEqual(Markdown.plainText("**13** 个 PR"), "13 个 PR")
    }

    static func parsesLongThematicBreaks() throws {
        let blocks = Markdown.parse("hello\n----\nworld")
        try expectEqual(blocks.count, 3)
        guard case .divider = blocks[1].kind else {
            throw TestFailure(description: "expected divider")
        }
    }

    static func highlightMarksKeywordsStringsAndComments() throws {
        let js = CodeHighlight.tokens(
            language: "js",
            source: "const n = 1 // hi\nfunction Copy(id) { return 'x' }"
        )
        try expect(js.contains { $0.text == "const" && $0.kind == .keyword })
        try expect(js.contains { $0.text == "function" && $0.kind == .keyword })
        try expect(js.contains { $0.text == "1" && $0.kind == .number })
        try expect(js.contains { $0.text == "// hi" && $0.kind == .comment })
        try expect(js.contains { $0.text == "'x'" && $0.kind == .string })
        try expect(js.contains { $0.text == "Copy" && $0.kind == .type })

        let py = CodeHighlight.tokens(language: "python", source: "def run():\n    # note\n    return True")
        try expect(py.contains { $0.text == "def" && $0.kind == .keyword })
        try expect(py.contains { $0.text == "# note" && $0.kind == .comment })
        try expect(py.contains { $0.text == "True" && $0.kind == .keyword })

        let joined = CodeHighlight.tokens(language: "swift", source: "let n = 1").map(\.text).joined()
        try expectEqual(joined, "let n = 1")
    }

    static func numericTableValueKeepsCountsAndRejectsLongIDs() throws {
        try expect(Markdown.isNumericTableValue("13"))
        try expect(Markdown.isNumericTableValue("1,280"))
        try expect(Markdown.isNumericTableValue("3.14"))
        try expect(Markdown.isNumericTableValue("2026"))
        try expect(!Markdown.isNumericTableValue("20260831145902446099"))
        try expect(!Markdown.isNumericTableValue("有"))
        try expect(!Markdown.isNumericTableValue("2026-12-01"))
    }

    static func joinsListItemsSeparatedByBlankLines() throws {
        let source = """
        ### 硬件

        - **机型**：Intel X79

        - **CPU**：Xeon

        - 内存：31 GB

        ### 计费

        - 按月
        """
        let blocks = Markdown.parse(source)
        try expectEqual(blocks.count, 4)
        guard case .list(let unordered, let bullets) = blocks[1].kind else {
            throw TestFailure(description: "expected hardware list")
        }
        try expect(!unordered)
        try expectEqual(bullets, ["**机型**：Intel X79", "**CPU**：Xeon", "内存：31 GB"])
        guard case .list(_, let billing) = blocks[3].kind else {
            throw TestFailure(description: "expected billing list")
        }
        try expectEqual(billing, ["按月"])
    }

    static func keepsOrderedNumbersWithNestedLists() throws {
        let source = """
        **已完成**

        1. 换票（空票卡死根因）
           - 校验微信
           - Setex 覆盖写入

        2. 41001 自愈
           发模板、拉关注

        3. 关注同步
           - SCAN 走和 subscribe 同一套绑定

        4. 其它收口
           - 回调日志不再打完整 token

        **测过**

        - ./cmd/a/
        """
        let blocks = Markdown.parse(source)
        try expectEqual(blocks.count, 4)
        guard case .paragraph(let intro) = blocks[0].kind else {
            throw TestFailure(description: "expected intro")
        }
        try expectEqual(intro, "**已完成**")
        guard case .list(let ordered, let items) = blocks[1].kind else {
            throw TestFailure(description: "expected numbered list")
        }
        try expect(ordered)
        try expectEqual(items.count, 4)
        try expectEqual(items[0], "换票（空票卡死根因）\n• 校验微信\n• Setex 覆盖写入")
        try expectEqual(items[1], "41001 自愈\n发模板、拉关注")
        try expectEqual(items[2], "关注同步\n• SCAN 走和 subscribe 同一套绑定")
        try expectEqual(items[3], "其它收口\n• 回调日志不再打完整 token")
        guard case .paragraph(let outro) = blocks[2].kind else {
            throw TestFailure(description: "expected outro")
        }
        try expectEqual(outro, "**测过**")
        guard case .list(let unordered, let bullets) = blocks[3].kind else {
            throw TestFailure(description: "expected trailing bullets")
        }
        try expect(!unordered)
        try expectEqual(bullets, ["./cmd/a/"])
    }

    static func dropsTrailingEmptyTableColumns() throws {
        let source = """
        | 类型 | 条数 | |
        | --- | --- | --- |
        | 登录 | 90 | |
        | 注册 | 9 | |
        """
        let blocks = Markdown.parse(source)
        guard case .table(let headers, let rows) = blocks[0].kind else {
            throw TestFailure(description: "expected table")
        }
        try expectEqual(headers, ["类型", "条数"])
        try expectEqual(rows, [["登录", "90"], ["注册", "9"]])
    }
}
