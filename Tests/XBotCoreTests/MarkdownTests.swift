import Foundation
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
        guard case .table(let headers, let rows, _) = blocks[1].kind else {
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
        guard case .list(let bullets) = blocks[2].kind else {
            throw TestFailure(description: "expected bullets")
        }
        try expect(!bullets.ordered)
        try expectEqual(bullets.items.map(\.text), ["one", "two"])
        guard case .list(let numbers) = blocks[3].kind else {
            throw TestFailure(description: "expected numbered list")
        }
        try expect(numbers.ordered)
        try expectEqual(numbers.items.map(\.text), ["first", "second"])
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

    static func highlightReconstructsSourceAndMergesPunctuation() throws {
        let source = "print(\"你好\");Copy({id})"
        let tokens = CodeHighlight.tokens(language: "js", source: source)
        try expectEqual(tokens.map(\.text).joined(), source)
        try expect(tokens.contains { $0.text == "Copy" && $0.kind == .type })
        try expect(tokens.contains { $0.text == "\"你好\"" && $0.kind == .string })
        try expectEqual(tokens.filter { $0.kind == .punct }.map(\.text), ["(", ");", "({", "})"])
    }

    static func highlightKeepsPythonTripleQuotesAndLineComments() throws {
        let source = "x = \"\"\"a\"\"\"\n# note\ny = '''b'''"
        let tokens = CodeHighlight.tokens(language: "python", source: source)
        try expectEqual(tokens.map(\.text).joined(), source)
        try expect(tokens.contains { $0.text == "\"\"\"a\"\"\"" && $0.kind == .string })
        try expect(tokens.contains { $0.text == "'''b'''" && $0.kind == .string })
        try expect(tokens.contains { $0.text == "# note" && $0.kind == .comment })
    }

    static func highlightLargeSourceStaysFastAndComplete() throws {
        let snippet = "const Copy = (id) => { return 'x' + id; } // hi\n"
        let source = String(repeating: snippet, count: 4_000)
        try expect(source.utf8.count > CodeHighlight.maxHighlightedUTF8Bytes)
        let started = Date()
        let tokens = CodeHighlight.tokens(language: "js", source: source)
        let elapsed = Date().timeIntervalSince(started)
        try expect(elapsed < 0.25, "highlight took \(elapsed)s")
        try expectEqual(tokens.map(\.text).joined(), source)
        try expect(tokens.contains { $0.text == "const" && $0.kind == .keyword })
        try expect(tokens.last?.kind == .plain)
        try expect((tokens.last?.text.utf8.count ?? 0) > 1_000)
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
        guard case .list(let bullets) = blocks[1].kind else {
            throw TestFailure(description: "expected hardware list")
        }
        try expect(!bullets.ordered)
        try expectEqual(bullets.items.map(\.text), ["**机型**：Intel X79", "**CPU**：Xeon", "内存：31 GB"])
        guard case .list(let billing) = blocks[3].kind else {
            throw TestFailure(description: "expected billing list")
        }
        try expectEqual(billing.items.map(\.text), ["按月"])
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
        guard case .list(let list) = blocks[1].kind else {
            throw TestFailure(description: "expected numbered list")
        }
        try expect(list.ordered)
        try expectEqual(list.items.count, 4)
        try expectEqual(list.items[0].text, "换票（空票卡死根因）")
        try expectEqual(list.items[0].nested.count, 1)
        try expect(!list.items[0].nested[0].ordered)
        try expectEqual(list.items[0].nested[0].items.map(\.text), ["校验微信", "Setex 覆盖写入"])
        try expectEqual(list.items[1].text, "41001 自愈\n发模板、拉关注")
        try expectEqual(list.items[2].text, "关注同步")
        try expectEqual(list.items[2].nested[0].items.map(\.text), ["SCAN 走和 subscribe 同一套绑定"])
        try expectEqual(list.items[3].text, "其它收口")
        try expectEqual(list.items[3].nested[0].items.map(\.text), ["回调日志不再打完整 token"])
        try expectEqual(list.items.map(\.number), [1, 2, 3, 4])
        guard case .paragraph(let outro) = blocks[2].kind else {
            throw TestFailure(description: "expected outro")
        }
        try expectEqual(outro, "**测过**")
        guard case .list(let bullets) = blocks[3].kind else {
            throw TestFailure(description: "expected trailing bullets")
        }
        try expect(!bullets.ordered)
        try expectEqual(bullets.items.map(\.text), ["./cmd/a/"])
    }

    static func dropsTrailingEmptyTableColumns() throws {
        let source = """
        | 类型 | 条数 | |
        | --- | --- | --- |
        | 登录 | 90 | |
        | 注册 | 9 | |
        """
        let blocks = Markdown.parse(source)
        guard case .table(let headers, let rows, _) = blocks[0].kind else {
            throw TestFailure(description: "expected table")
        }
        try expectEqual(headers, ["类型", "条数"])
        try expectEqual(rows, [["登录", "90"], ["注册", "9"]])
    }

    static func parsesPlusAndTaskLists() throws {
        let source = """
        + one
        + [ ] two
        + [x] three
        """
        let blocks = Markdown.parse(source)
        try expectEqual(blocks.count, 1)
        guard case .list(let list) = blocks[0].kind else {
            throw TestFailure(description: "expected plus list")
        }
        try expect(!list.ordered)
        try expectEqual(list.items.map(\.text), ["one", "two", "three"])
        try expectEqual(list.items.map(\.checked), [nil, false, true])
    }

    static func keepsOrderedStartNumbers() throws {
        let source = """
        3. three
        4. four
        """
        let blocks = Markdown.parse(source)
        guard case .list(let list) = blocks[0].kind else {
            throw TestFailure(description: "expected ordered list")
        }
        try expect(list.ordered)
        try expectEqual(list.items.map(\.number), [3, 4])
        try expectEqual(list.items.map(\.text), ["three", "four"])
    }

    static func fenceLanguageTakesFirstToken() throws {
        let source = """
        ```swift title="a.swift"
        let n = 1
        ```

        ~~~js
        const n = 1
        ~~~
        """
        let blocks = Markdown.parse(source)
        try expectEqual(blocks.count, 2)
        guard case .code(let swift, let swiftBody) = blocks[0].kind else {
            throw TestFailure(description: "expected swift fence")
        }
        try expectEqual(swift, "swift")
        try expectEqual(swiftBody, "let n = 1")
        guard case .code(let js, let jsBody) = blocks[1].kind else {
            throw TestFailure(description: "expected tilde fence")
        }
        try expectEqual(js, "js")
        try expectEqual(jsBody, "const n = 1")
    }

    static func parsesTableAlignments() throws {
        let source = """
        | left | center | right | none |
        | :--- | :---: | ---: | --- |
        | a | b | c | d |
        """
        let blocks = Markdown.parse(source)
        guard case .table(let headers, let rows, let alignments) = blocks[0].kind else {
            throw TestFailure(description: "expected aligned table")
        }
        try expectEqual(headers, ["left", "center", "right", "none"])
        try expectEqual(rows, [["a", "b", "c", "d"]])
        try expectEqual(alignments, [.left, .center, .right, .none])
    }

    static func plainTextKeepsSnakeCase() throws {
        try expectEqual(Markdown.plainText("use foo_bar_baz here"), "use foo_bar_baz here")
        try expectEqual(Markdown.plainText("_italic_ and **bold**"), "italic and bold")
        try expectEqual(Markdown.plainText("~~gone~~"), "gone")
        try expectEqual(Markdown.plainText("![alt](https://x)"), "alt")
    }

    static func quoteKeepsInnerList() throws {
        let source = """
        > note
        > - one
        > - two
        """
        let blocks = Markdown.parse(source)
        try expectEqual(blocks.count, 1)
        guard case .quote(let text) = blocks[0].kind else {
            throw TestFailure(description: "expected quote")
        }
        let inner = Markdown.parse(text)
        try expectEqual(inner.count, 2)
        guard case .paragraph(let intro) = inner[0].kind else {
            throw TestFailure(description: "expected quote intro")
        }
        try expectEqual(intro, "note")
        guard case .list(let list) = inner[1].kind else {
            throw TestFailure(description: "expected quote list")
        }
        try expectEqual(list.items.map(\.text), ["one", "two"])
    }
}
