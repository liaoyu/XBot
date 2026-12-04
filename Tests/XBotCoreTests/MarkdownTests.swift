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
