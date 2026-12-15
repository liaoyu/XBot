import Foundation

public enum MarkdownTableAlignment: Equatable {
    case none
    case left
    case center
    case right
}

public struct MarkdownList: Equatable {
    public var ordered: Bool
    public var items: [MarkdownListItem]

    public init(ordered: Bool, items: [MarkdownListItem]) {
        self.ordered = ordered
        self.items = items
    }
}

public struct MarkdownListItem: Equatable {
    public var text: String
    public var number: Int?
    public var checked: Bool?
    public var nested: [MarkdownList]

    public init(text: String, number: Int? = nil, checked: Bool? = nil, nested: [MarkdownList] = []) {
        self.text = text
        self.number = number
        self.checked = checked
        self.nested = nested
    }
}

public struct MarkdownBlock: Equatable, Identifiable {
    public var id: String
    public var kind: Kind

    public init(id: String, kind: Kind) {
        self.id = id
        self.kind = kind
    }

    public enum Kind: Equatable {
        case paragraph(String)
        case heading(level: Int, text: String)
        case code(language: String, text: String)
        case list(MarkdownList)
        case table(headers: [String], rows: [[String]], alignments: [MarkdownTableAlignment])
        case quote(String)
        case divider
    }
}

public enum Markdown {
    public static func parse(_ source: String) -> [MarkdownBlock] {
        let lines = source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        var blocks: [MarkdownBlock] = []
        var index = 0
        var sequence = 0

        func append(_ kind: MarkdownBlock.Kind) {
            blocks.append(MarkdownBlock(id: "\(sequence)-\(tag(kind))", kind: kind))
            sequence += 1
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                index += 1
                continue
            }

            if isFence(trimmed) {
                let language = fenceLanguage(trimmed)
                let marker = trimmed.hasPrefix("~~~") ? "~~~" : "```"
                index += 1
                var body: [String] = []
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(marker) {
                    body.append(lines[index])
                    index += 1
                }
                if index < lines.count { index += 1 }
                append(.code(language: language, text: body.joined(separator: "\n")))
                continue
            }

            if let heading = heading(from: trimmed) {
                append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            if isRule(trimmed) {
                append(.divider)
                index += 1
                continue
            }

            if isTableRow(line), index + 1 < lines.count, isTableSeparator(lines[index + 1]) {
                let alignments = tableAlignments(lines[index + 1])
                var rows = [splitCells(line)]
                index += 2
                while index < lines.count, isTableRow(lines[index]) {
                    rows.append(splitCells(lines[index]))
                    index += 1
                }
                let headers = rows.removeFirst()
                let table = normalizeTable(headers: headers, rows: rows, alignments: alignments)
                append(.table(headers: table.headers, rows: table.rows, alignments: table.alignments))
                continue
            }

            if let item = listItem(from: line) {
                append(.list(readList(startingAt: &index, lines: lines, ordered: item.ordered, indent: item.indent)))
                continue
            }

            if trimmed.hasPrefix(">") {
                var quote: [String] = [quoteLine(trimmed)]
                index += 1
                while index < lines.count {
                    let next = lines[index].trimmingCharacters(in: .whitespaces)
                    guard next.hasPrefix(">") else { break }
                    quote.append(quoteLine(next))
                    index += 1
                }
                append(.quote(quote.joined(separator: "\n")))
                continue
            }

            var paragraph = [line]
            index += 1
            while index < lines.count {
                let next = lines[index]
                let nextTrimmed = next.trimmingCharacters(in: .whitespaces)
                if nextTrimmed.isEmpty { break }
                if isFence(nextTrimmed) { break }
                if heading(from: nextTrimmed) != nil { break }
                if isRule(nextTrimmed) { break }
                if isTableRow(next), index + 1 < lines.count, isTableSeparator(lines[index + 1]) { break }
                if listItem(from: nextTrimmed) != nil { break }
                if nextTrimmed.hasPrefix(">") { break }
                paragraph.append(next)
                index += 1
            }
            append(.paragraph(paragraph.joined(separator: "\n")))
        }

        return blocks
    }

    public static func plainText(_ markdown: String) -> String {
        markdown
            .replacingOccurrences(of: #"!\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\*\*(.+?)\*\*"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"__(.+?)__"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"~~(.+?)~~"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(?<!\*)\*(?!\*)(.+?)(?<!\*)\*(?!\*)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(?<![A-Za-z0-9_])_(?!_)(.+?)(?<!_)_(?![A-Za-z0-9_])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "`([^`]+)`", with: "$1", options: .regularExpression)
    }

    /// Counts and prices stay numeric; long digit IDs do not.
    public static func isNumericTableValue(_ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return false }
        guard value.range(of: #"^[0-9][0-9,.\s]*$"#, options: .regularExpression) != nil else { return false }
        let digits = value.filter(\.isNumber)
        let hasSeparator = value.contains { $0 == "." || $0 == "," }
        if !hasSeparator, digits.count >= 12 { return false }
        return true
    }

    private static func tag(_ kind: MarkdownBlock.Kind) -> String {
        switch kind {
        case .paragraph: return "p"
        case .heading: return "h"
        case .code: return "code"
        case .list: return "list"
        case .table: return "table"
        case .quote: return "quote"
        case .divider: return "hr"
        }
    }

    private static func heading(from trimmed: String) -> (level: Int, text: String)? {
        guard trimmed.hasPrefix("#") else { return nil }
        var level = 0
        for character in trimmed {
            if character == "#" { level += 1 } else { break }
        }
        guard (1...6).contains(level), trimmed.count > level else { return nil }
        let rest = trimmed.dropFirst(level)
        guard rest.first?.isWhitespace == true else { return nil }
        return (level, rest.trimmingCharacters(in: .whitespaces))
    }

    private static func isRule(_ trimmed: String) -> Bool {
        let compact = trimmed.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3 else { return false }
        return compact.allSatisfy { $0 == "-" }
            || compact.allSatisfy { $0 == "*" }
            || compact.allSatisfy { $0 == "_" }
    }

    private static func isFence(_ trimmed: String) -> Bool {
        trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~")
    }

    private static func fenceLanguage(_ trimmed: String) -> String {
        var rest = trimmed
        if rest.hasPrefix("```") || rest.hasPrefix("~~~") {
            rest = String(rest.dropFirst(3))
        }
        rest = rest.trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return "" }
        let token = rest.split(whereSeparator: { $0.isWhitespace || $0 == "{" || $0 == "," }).first.map(String.init) ?? rest
        return token.hasPrefix(".") ? String(token.dropFirst()) : token
    }

    private static func isTableRow(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.contains("|") && !isTableSeparator(trimmed)
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let cells = splitCells(line)
        guard cells.count >= 2 else { return false }
        return cells.allSatisfy { cell in
            let marks = cell.replacingOccurrences(of: ":", with: "").trimmingCharacters(in: .whitespaces)
            return !marks.isEmpty && marks.allSatisfy { $0 == "-" }
        }
    }

    private static func tableAlignments(_ line: String) -> [MarkdownTableAlignment] {
        splitCells(line).map { cell in
            let trimmed = cell.trimmingCharacters(in: .whitespaces)
            let leading = trimmed.hasPrefix(":")
            let trailing = trimmed.hasSuffix(":")
            switch (leading, trailing) {
            case (true, true): return .center
            case (false, true): return .right
            case (true, false): return .left
            default: return .none
            }
        }
    }

    private static func splitCells(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func listItem(from line: String) -> (ordered: Bool, text: String, indent: Int, number: Int?)? {
        let indent = leadingIndent(line)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
            return (false, String(trimmed.dropFirst(2)), indent, nil)
        }
        guard let dot = trimmed.firstIndex(of: "."),
              trimmed[..<dot].allSatisfy(\.isNumber),
              !trimmed[..<dot].isEmpty else { return nil }
        let rest = trimmed[dot...]
        guard rest.hasPrefix(". ") else { return nil }
        return (true, String(rest.dropFirst(2)), indent, Int(trimmed[..<dot]))
    }

    private static func taskMarker(from text: String) -> (checked: Bool?, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("[") else { return (nil, text) }
        let rest = trimmed.dropFirst()
        guard let close = rest.firstIndex(of: "]") else { return (nil, text) }
        let mark = rest[..<close].trimmingCharacters(in: .whitespaces)
        let after = rest[rest.index(after: close)...]
        let remainder = after.first?.isWhitespace == true
            ? String(after.drop(while: \.isWhitespace))
            : String(after)
        if mark.isEmpty { return (false, remainder) }
        if mark == "x" || mark == "X" { return (true, remainder) }
        return (nil, text)
    }

    private static func leadingIndent(_ line: String) -> Int {
        var count = 0
        for character in line {
            if character == " " {
                count += 1
            } else if character == "\t" {
                count += 4
            } else {
                break
            }
        }
        return count
    }

    private static func continuesList(_ line: String, ordered: Bool, indent: Int) -> Bool {
        if let item = listItem(from: line) {
            if item.indent == indent { return item.ordered == ordered }
            return item.indent > indent
        }
        return leadingIndent(line) > indent
    }

    private static func readList(
        startingAt index: inout Int,
        lines: [String],
        ordered: Bool,
        indent: Int
    ) -> MarkdownList {
        var items: [MarkdownListItem] = []
        while index < lines.count {
            let next = lines[index]
            let nextTrimmed = next.trimmingCharacters(in: .whitespaces)
            if nextTrimmed.isEmpty {
                let lookahead = lines[(index + 1)...].first {
                    !$0.trimmingCharacters(in: .whitespaces).isEmpty
                }
                if let lookahead, continuesList(lookahead, ordered: ordered, indent: indent) {
                    index += 1
                    continue
                }
                break
            }
            if let nextItem = listItem(from: next), nextItem.indent == indent {
                if nextItem.ordered != ordered { break }
                let task = taskMarker(from: nextItem.text)
                items.append(MarkdownListItem(
                    text: task.text,
                    number: nextItem.number,
                    checked: task.checked
                ))
                index += 1
                continue
            }
            if leadingIndent(next) > indent, !items.isEmpty {
                if let nestedItem = listItem(from: next) {
                    items[items.count - 1].nested.append(
                        readList(startingAt: &index, lines: lines, ordered: nestedItem.ordered, indent: nestedItem.indent)
                    )
                } else {
                    items[items.count - 1].text += "\n" + nextTrimmed
                    index += 1
                }
                continue
            }
            break
        }
        return MarkdownList(ordered: ordered, items: items)
    }

    public static func normalizeTable(
        headers: [String],
        rows: [[String]],
        alignments: [MarkdownTableAlignment] = []
    ) -> (headers: [String], rows: [[String]], alignments: [MarkdownTableAlignment]) {
        let width = max(headers.count, rows.map(\.count).max() ?? 0, alignments.count)
        func padded(_ cells: [String]) -> [String] {
            if cells.count >= width { return Array(cells.prefix(width)) }
            return cells + Array(repeating: "", count: width - cells.count)
        }
        func paddedAlign(_ values: [MarkdownTableAlignment]) -> [MarkdownTableAlignment] {
            if values.count >= width { return Array(values.prefix(width)) }
            return values + Array(repeating: .none, count: width - values.count)
        }
        var nextHeaders = padded(headers)
        var nextRows = rows.map(padded)
        var nextAlign = paddedAlign(alignments)
        while nextHeaders.count > 1 {
            let last = (nextHeaders.last ?? "").trimmingCharacters(in: .whitespaces)
            let empty = last.isEmpty && nextRows.allSatisfy {
                ($0.last ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            }
            guard empty, nextHeaders.count > 1 else { break }
            nextHeaders.removeLast()
            nextRows = nextRows.map { Array($0.dropLast()) }
            if !nextAlign.isEmpty { nextAlign.removeLast() }
        }
        return (nextHeaders, nextRows, nextAlign)
    }

    private static func quoteLine(_ trimmed: String) -> String {
        var text = trimmed
        if text.hasPrefix(">") { text.removeFirst() }
        if text.hasPrefix(" ") { text.removeFirst() }
        return text
    }
}
