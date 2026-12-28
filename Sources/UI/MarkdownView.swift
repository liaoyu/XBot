import AppKit
import SwiftUI
import XBotCore

struct MarkdownView: View, Equatable {
    var text: String
    var incomplete: Bool = false

    var body: some View {
        let groups = RenderCache.groups(for: text, incomplete: incomplete) {
            grouped(Markdown.parse(text), incomplete: incomplete)
        }
        VStack(alignment: .leading, spacing: 12) {
            ForEach(groups) { group in
                groupView(group)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: incomplete && groups.isEmpty ? 24 : 0, alignment: .topLeading)
    }

    @ViewBuilder
    private func groupView(_ group: RenderGroup) -> some View {
        switch group.kind {
        case .prose(let key, let blocks):
            SelectableText(
                text: key,
                style: .prose,
                attributed: RenderCache.attributed(for: "p\u{0}" + key) { MarkdownAttributed.prose(blocks) }
            )
        case .code(let language, let text):
            codeBlock(language: language, text: text)
        case .table(let headers, let rows, let alignments):
            MarkdownTableView(headers: headers, rows: rows, alignments: alignments)
        }
    }

    private func grouped(_ blocks: [MarkdownBlock], incomplete: Bool) -> [RenderGroup] {
        var groups: [RenderGroup] = []
        var prose: [MarkdownBlock] = []

        func flushProse() {
            guard !prose.isEmpty else { return }
            groups.append(RenderGroup(
                id: prose.map(\.id).joined(separator: "|"),
                kind: .prose(MarkdownAttributed.proseKey(prose), prose)
            ))
            prose = []
        }

        for block in blocks {
            switch block.kind {
            case .code(let language, let text):
                flushProse()
                groups.append(RenderGroup(id: block.id, kind: .code(language, text)))
            case .table(let headers, let rows, let alignments):
                flushProse()
                groups.append(RenderGroup(id: block.id, kind: .table(headers, rows, alignments)))
            default:
                prose.append(block)
            }
        }
        // Keep finished prose stable while the last paragraph is still streaming.
        if incomplete, prose.count > 1 {
            let last = prose.removeLast()
            flushProse()
            prose = [last]
        }
        flushProse()
        return groups
    }

    private func codeBlock(language: String, text: String) -> some View {
        CodeBlockView(language: language, text: text)
    }

    fileprivate static func highlighted(language: String, text: String) -> AttributedString {
        let source = text.isEmpty ? " " : text
        let font = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        let tokens = CodeHighlight.tokens(language: language, source: source)
        if tokens.count <= 1 {
            let ns = NSAttributedString(string: source, attributes: [
                .font: font,
                .foregroundColor: Theme.NS.text
            ])
            return AttributedString(ns)
        }
        let result = NSMutableAttributedString()
        result.beginEditing()
        for token in tokens {
            result.append(NSAttributedString(string: token.text, attributes: [
                .font: font,
                .foregroundColor: color(for: token.kind)
            ]))
        }
        result.endEditing()
        return AttributedString(result)
    }

    fileprivate static func color(for kind: CodeToken.Kind) -> NSColor {
        switch kind {
        case .plain: return Theme.NS.text
        case .keyword: return Theme.NS.codeKeyword
        case .string: return Theme.NS.codeString
        case .comment: return Theme.NS.textMuted
        case .number: return Theme.NS.codeNumber
        case .type: return Theme.NS.codeType
        case .punct: return Theme.NS.textMuted
        }
    }
}

private struct CodeBlockView: View {
    var language: String
    var text: String
    @State private var hovering = false
    @State private var copied = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ScrollView(.horizontal, showsIndicators: false) {
                Text(RenderCache.highlighted(for: language + "\u{0}" + text) {
                    MarkdownView.highlighted(language: language, text: text)
                })
                .textSelection(.enabled)
                .padding(12)
                .padding(.trailing, 28)
            }
            if hovering || copied {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        copied = false
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "square.on.square")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(copied ? Theme.text : Theme.textMuted)
                        .frame(width: 22, height: 22)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointerCursor()
                .padding(8)
                .tooltip(copied ? "已复制" : "复制")
                .transition(.opacity)
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 1)
        )
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.easeOut(duration: 0.12), value: copied)
    }
}

private struct RenderGroup: Identifiable {
    var id: String
    var kind: Kind

    enum Kind {
        case prose(String, [MarkdownBlock])
        case code(String, String)
        case table([String], [[String]], [MarkdownTableAlignment])
    }
}

/// Markdown parsing and NSAttributedString building are expensive; streaming re-renders hit the same inputs repeatedly.
private enum RenderCache {
    private final class Box<T>: NSObject {
        let value: T
        init(_ value: T) { self.value = value }
    }

    private static let groupCache = makeCache(Box<[RenderGroup]>.self)
    private static let attributedCache = makeCache(NSAttributedString.self)
    private static let highlightCache = makeCache(Box<AttributedString>.self)

    private static func makeCache<T: AnyObject>(_: T.Type) -> NSCache<NSString, T> {
        let cache = NSCache<NSString, T>()
        cache.countLimit = 400
        return cache
    }

    static func groups(for text: String, incomplete: Bool, make: () -> [RenderGroup]) -> [RenderGroup] {
        let key = (incomplete ? "1\u{0}" : "0\u{0}") + text as NSString
        if let hit = groupCache.object(forKey: key) { return hit.value }
        let value = make()
        groupCache.setObject(Box(value), forKey: key)
        return value
    }

    static func attributed(for key: String, make: () -> NSAttributedString) -> NSAttributedString {
        let key = key as NSString
        if let hit = attributedCache.object(forKey: key) { return hit }
        let value = make()
        attributedCache.setObject(value, forKey: key)
        return value
    }

    static func highlighted(for key: String, make: () -> AttributedString) -> AttributedString {
        let key = key as NSString
        if let hit = highlightCache.object(forKey: key) { return hit.value }
        let value = make()
        highlightCache.setObject(Box(value), forKey: key)
        return value
    }
}

private struct MarkdownTableView: View {
    var headers: [String]
    var rows: [[String]]
    var alignments: [MarkdownTableAlignment]

    var body: some View {
        let table = Markdown.normalizeTable(headers: headers, rows: rows, alignments: alignments)
        let key = MarkdownAttributed.tableKey(headers: table.headers, rows: table.rows, alignments: table.alignments)
        let naturalWidth = MarkdownAttributed.tableNaturalWidth(headers: table.headers, rows: table.rows)
        let attributed = RenderCache.attributed(for: "t\u{0}" + key) {
            MarkdownAttributed.table(headers: table.headers, rows: table.rows, alignments: table.alignments)
        }
        let content = SelectableText(
            text: key,
            style: .table,
            attributed: attributed,
            minWidth: naturalWidth
        )
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 1)
        )
        ViewThatFits(in: .horizontal) {
            content
            ScrollView(.horizontal, showsIndicators: false) {
                content
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum MarkdownAttributed {
    static func proseKey(_ blocks: [MarkdownBlock]) -> String {
        blocks.map { block in
            switch block.kind {
            case .paragraph(let text), .quote(let text): return text
            case .heading(let level, let text): return "\(level):\(text)"
            case .list(let list): return listKey(list)
            case .divider: return "---"
            case .code, .table: return ""
            }
        }.joined(separator: "\n\n")
    }

    private static func listKey(_ list: MarkdownList) -> String {
        let mark = list.ordered ? "1." : "-"
        return mark + list.items.map { item in
            let task = item.checked.map { $0 ? "[x]" : "[ ]" } ?? ""
            let nested = item.nested.map { "\n" + listKey($0) }.joined()
            return "\(task)\(item.text)\(nested)"
        }.joined(separator: "\n")
    }

    static func tableKey(headers: [String], rows: [[String]], alignments: [MarkdownTableAlignment] = []) -> String {
        let align = alignments.map {
            switch $0 {
            case .none: return "-"
            case .left: return "l"
            case .center: return "c"
            case .right: return "r"
            }
        }.joined()
        return align + "\n" + ([headers] + rows).map { $0.joined(separator: "\t") }.joined(separator: "\n")
    }

    static func tableNaturalWidth(headers: [String], rows: [[String]]) -> CGFloat {
        let columns = max(headers.count, 1)
        let numeric = Set((0..<columns).filter { isNumericColumn($0, rows: rows) })
        return ceil(columnWidths(headers: headers, rows: rows, numeric: numeric).reduce(0, +))
    }

    static func table(
        headers: [String],
        rows: [[String]],
        alignments: [MarkdownTableAlignment] = []
    ) -> NSAttributedString {
        let columns = max(headers.count, 1)
        let numeric = Set((0..<columns).filter { isNumericColumn($0, rows: rows) })
        let widths = columnWidths(headers: headers, rows: rows, numeric: numeric)
        let totalWidth = widths.reduce(0, +)
        let table = NSTextTable()
        table.numberOfColumns = columns
        table.collapsesBorders = true
        table.hidesEmptyCells = false
        table.layoutAlgorithm = .fixedLayoutAlgorithm
        table.setValue(totalWidth, type: .absoluteValueType, for: .width)

        let result = NSMutableAttributedString()
        let lastRow = rows.count
        func appendCell(_ raw: String, row: Int, column: Int, isLast: Bool) {
            let header = row == 0
            let font = header ? tableHeaderFont : tableCellFont
            let color = header ? mutedColor : textColor
            let content = cellContent(raw, font: font, color: color)
            if !isLast {
                content.append(NSAttributedString(string: "\n"))
            }

            let block = NSTextTableBlock(
                table: table,
                startingRow: row,
                rowSpan: 1,
                startingColumn: column,
                columnSpan: 1
            )
            block.verticalAlignment = .topAlignment
            block.setWidth(12, type: .absoluteValueType, for: .padding, edge: .minX)
            block.setWidth(12, type: .absoluteValueType, for: .padding, edge: .maxX)
            block.setWidth(8, type: .absoluteValueType, for: .padding, edge: .minY)
            block.setWidth(8, type: .absoluteValueType, for: .padding, edge: .maxY)
            block.setValue(32, type: .absoluteValueType, for: .minimumHeight)
            block.setValue(widths[column], type: .absoluteValueType, for: .width)
            if header {
                block.backgroundColor = faintColor
            }
            if column > 0 {
                block.setWidth(1, type: .absoluteValueType, for: .border, edge: .minX)
                block.setBorderColor(hairlineColor, for: .minX)
            }
            if row < lastRow {
                block.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY)
                block.setBorderColor(row == 0 ? hairlineColor : rowLineColor, for: .maxY)
            }

            let lineHeight = ceil(font.ascender - font.descender) + 2
            let style = NSMutableParagraphStyle()
            style.textBlocks = [block]
            style.paragraphSpacing = 0
            style.paragraphSpacingBefore = 0
            style.lineBreakMode = .byWordWrapping
            style.hyphenationFactor = 0
            style.minimumLineHeight = lineHeight
            style.lineBreakStrategy = []
            let align = column < alignments.count ? alignments[column] : .none
            switch align {
            case .center:
                style.alignment = .center
            case .right:
                style.alignment = .right
            case .left:
                style.alignment = .left
            case .none:
                if numeric.contains(column) {
                    style.alignment = .right
                }
            }
            content.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: content.length))
            result.append(content)
        }

        for column in 0..<columns {
            appendCell(
                column < headers.count ? headers[column] : "",
                row: 0,
                column: column,
                isLast: rows.isEmpty && column == columns - 1
            )
        }
        for (index, row) in rows.enumerated() {
            for column in 0..<columns {
                appendCell(
                    column < row.count ? row[column] : "",
                    row: index + 1,
                    column: column,
                    isLast: index == rows.count - 1 && column == columns - 1
                )
            }
        }
        return result
    }

    private static func flattenCellText(_ markdown: String) -> String {
        markdown
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }

    private static func cellContent(_ markdown: String, font: NSFont, color: NSColor) -> NSMutableAttributedString {
        let content = markdownString(flattenCellText(markdown), font: font, color: color)
        while content.length > 0 {
            let last = (content.string as NSString).character(at: content.length - 1)
            guard last == 10 || last == 13 else { break }
            content.deleteCharacters(in: NSRange(location: content.length - 1, length: 1))
        }
        if content.length == 0 {
            content.append(NSAttributedString(string: " ", attributes: [
                .font: font,
                .foregroundColor: NSColor.clear
            ]))
        }
        return content
    }

    private static let tableCellPaddingX: CGFloat = 12
    private static let tableColumnSlack: CGFloat = 10

    private static func columnWidths(headers: [String], rows: [[String]], numeric: Set<Int>) -> [CGFloat] {
        let columns = max(headers.count, 1)
        let headerFont = tableHeaderFont
        let cellFont = tableCellFont
        var widths = Array(repeating: CGFloat(44), count: columns)
        func consider(_ text: String, column: Int, font: NSFont) {
            let cap: CGFloat = numeric.contains(column) ? 160 : 520
            let attributed = markdownString(flattenCellText(text), font: font, color: .black)
            let measured = measureLineWidth(attributed)
            widths[column] = max(widths[column], min(measured, cap))
        }
        for (column, header) in headers.enumerated() where column < columns {
            consider(header, column: column, font: headerFont)
        }
        for row in rows {
            for (column, text) in row.enumerated() where column < columns {
                consider(text, column: column, font: cellFont)
            }
        }
        return widths.map { ceil($0) + tableCellPaddingX * 2 + tableColumnSlack }
    }

    private static func measureLineWidth(_ attributed: NSAttributedString) -> CGFloat {
        guard attributed.length > 0 else { return 0 }
        let bounds = attributed.boundingRect(
            with: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading, .usesDeviceMetrics]
        )
        return ceil(bounds.width) + 2
    }

    private static func isNumericColumn(_ column: Int, rows: [[String]]) -> Bool {
        let values = rows.compactMap { row -> String? in
            guard row.indices.contains(column) else { return nil }
            let text = Markdown.plainText(row[column]).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        guard !values.isEmpty else { return false }
        return values.allSatisfy(Markdown.isNumericTableValue)
    }

    static func prose(_ blocks: [MarkdownBlock]) -> NSAttributedString {
        let blocks = mergeAdjacentLists(blocks)
        let result = NSMutableAttributedString()
        for (index, block) in blocks.enumerated() {
            let isFirst = index == 0
            let isLast = index == blocks.count - 1
            let key = "b\u{0}\(isFirst ? "1" : "0")\u{0}\(isLast ? "1" : "0")\u{0}" + blockKey(block)
            let piece = RenderCache.attributed(for: key) {
                string(for: block, isFirst: isFirst, isLast: isLast)
            }
            guard piece.length > 0 else { continue }
            if result.length > 0 {
                let last = (result.string as NSString).character(at: result.length - 1)
                if last != 10 {
                    result.append(NSAttributedString(string: "\n"))
                }
            }
            result.append(piece)
        }
        return result
    }

    private static func blockKey(_ block: MarkdownBlock) -> String {
        switch block.kind {
        case .paragraph(let text): return "p\u{0}" + text
        case .quote(let text): return "q\u{0}" + text
        case .heading(let level, let text): return "h\u{0}\(level)\u{0}" + text
        case .list(let list): return "l\u{0}" + listKey(list)
        case .divider: return "hr"
        case .code, .table: return ""
        }
    }

    private static func mergeAdjacentLists(_ blocks: [MarkdownBlock]) -> [MarkdownBlock] {
        var result: [MarkdownBlock] = []
        for block in blocks {
            if case .list(let list) = block.kind,
               let last = result.indices.last,
               case .list(let previous) = result[last].kind,
               previous.ordered == list.ordered {
                result[last] = MarkdownBlock(
                    id: result[last].id,
                    kind: .list(MarkdownList(ordered: list.ordered, items: previous.items + list.items))
                )
            } else {
                result.append(block)
            }
        }
        return result
    }

    private static func string(for block: MarkdownBlock, isFirst: Bool, isLast: Bool) -> NSAttributedString {
        let after: CGFloat = isLast ? 2 : 10
        switch block.kind {
        case .paragraph(let text):
            return styled(markdownString(text, font: bodyFont, color: textColor)) {
                applyBodyRhythm($0, after: after)
            }
        case .heading(let level, let text):
            return styled(markdownString(text, font: headingFont(level), color: textColor)) { style in
                style.paragraphSpacing = isLast ? 6 : 8
                style.paragraphSpacingBefore = isFirst ? 0 : 6
                style.lineSpacing = 1
                style.lineHeightMultiple = 1
            }
        case .list(let list):
            return renderList(list, depth: 0, isLastBlock: isLast)
        case .quote(let text):
            return quote(text, after: after)
        case .divider:
            return divider(after: after)
        case .code, .table:
            return NSAttributedString()
        }
    }

    private static func renderList(_ list: MarkdownList, depth: Int, isLastBlock: Bool) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let lineHeight = ceil(bodyFont.ascender - bodyFont.descender) + 3
        let bulletIndent: CGFloat = 16
        let depthIndent = CGFloat(depth) * 18
        let maxNumber = list.items.compactMap(\.number).max() ?? list.items.count
        let markerWidth: CGFloat = list.ordered ? (maxNumber >= 10 ? 28 : 22) : 16
        let baseIndent: CGFloat = (list.ordered ? 0 : bulletIndent) + depthIndent
        let textIndent = list.ordered ? depthIndent : baseIndent + markerWidth
        let continuationIndent = depthIndent + bulletIndent
        let items = list.items
        for (index, item) in items.enumerated() {
            let isLastItem = index == items.count - 1
            let isAbsoluteLast = isLastItem && isLastBlock && item.nested.isEmpty
            let marker: String
            let markerAttributes: [NSAttributedString.Key: Any]
            if list.ordered {
                marker = "\(item.number ?? (index + 1))."
                markerAttributes = [
                    .font: NSFont.systemFont(ofSize: bodyFont.pointSize, weight: .medium),
                    .foregroundColor: textColor
                ]
            } else {
                marker = "•"
                markerAttributes = [
                    .font: NSFont.systemFont(ofSize: bodyFont.pointSize, weight: .heavy),
                    .foregroundColor: mutedColor
                ]
            }
            let lines = item.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            let title = lines.first ?? ""
            let continuation = Array(lines.dropFirst())
            let heading = NSMutableAttributedString(
                string: list.ordered ? "\(marker) " : "\(marker)\t",
                attributes: markerAttributes
            )
            if let checked = item.checked {
                heading.append(NSAttributedString(string: checked ? "☑ " : "☐ ", attributes: [
                    .font: bodyFont,
                    .foregroundColor: mutedColor
                ]))
            }
            heading.append(markdownString(title, font: bodyFont, color: textColor))
            let hasMore = !continuation.isEmpty || !item.nested.isEmpty || !isAbsoluteLast
            if hasMore {
                heading.append(NSAttributedString(string: "\n"))
            }
            result.append(styled(heading) { style in
                style.headIndent = textIndent
                style.firstLineHeadIndent = baseIndent
                style.tabStops = list.ordered ? [] : [NSTextTab(textAlignment: .left, location: textIndent, options: [:])]
                style.defaultTabInterval = markerWidth
                style.minimumLineHeight = lineHeight
                style.lineHeightMultiple = 1
                style.lineSpacing = 0
                style.paragraphSpacingBefore = 0
                style.paragraphSpacing = continuation.isEmpty && item.nested.isEmpty
                    ? (isLastItem ? (isLastBlock ? 0 : 10) : 5)
                    : 3
            })
            for (lineIndex, line) in continuation.enumerated() {
                let isLastLine = lineIndex == continuation.count - 1
                let piece = NSMutableAttributedString()
                piece.append(markdownString(line, font: bodyFont, color: textColor))
                if !isLastLine || !item.nested.isEmpty || !isAbsoluteLast {
                    piece.append(NSAttributedString(string: "\n"))
                }
                result.append(styled(piece) { style in
                    style.headIndent = continuationIndent
                    style.firstLineHeadIndent = continuationIndent
                    style.tabStops = [NSTextTab(textAlignment: .left, location: continuationIndent + 14, options: [:])]
                    style.defaultTabInterval = 14
                    style.minimumLineHeight = lineHeight
                    style.lineHeightMultiple = 1
                    style.lineSpacing = 0
                    style.paragraphSpacingBefore = 0
                    style.paragraphSpacing = isLastLine && item.nested.isEmpty
                        ? (isLastItem ? (isLastBlock ? 0 : 10) : 5)
                        : 3
                })
            }
            for (nestedIndex, nested) in item.nested.enumerated() {
                let nestedIsLast = isLastItem && nestedIndex == item.nested.count - 1
                result.append(renderList(nested, depth: depth + 1, isLastBlock: isLastBlock && nestedIsLast))
            }
        }
        return result
    }

    private static func quote(_ text: String, after: CGFloat) -> NSAttributedString {
        let inner = Markdown.parse(text).filter {
            switch $0.kind {
            case .code, .table: return false
            default: return true
            }
        }
        let content: NSMutableAttributedString
        if isPlainQuote(inner, source: text) {
            content = markdownString(text, font: bodyFont, color: mutedColor)
        } else {
            content = NSMutableAttributedString(attributedString: prose(inner))
            recolorNonLinks(content, color: mutedColor)
        }
        return applyQuoteBar(content, after: after)
    }

    private static func isPlainQuote(_ blocks: [MarkdownBlock], source: String) -> Bool {
        if blocks.isEmpty { return true }
        guard blocks.count == 1, case .paragraph(let only) = blocks[0].kind else { return false }
        return only == source
    }

    private static func recolorNonLinks(_ string: NSMutableAttributedString, color: NSColor) {
        let full = NSRange(location: 0, length: string.length)
        string.enumerateAttribute(.link, in: full) { value, range, _ in
            guard value == nil else { return }
            string.addAttribute(.foregroundColor, value: color, range: range)
        }
    }

    private static func applyQuoteBar(_ string: NSMutableAttributedString, after: CGFloat) -> NSMutableAttributedString {
        guard string.length > 0 else { return string }
        let ns = string.string as NSString
        var location = 0
        while location < ns.length {
            let paragraph = ns.paragraphRange(for: NSRange(location: location, length: 0))
            let existing = string.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) as? NSParagraphStyle
            let style = (existing?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
            let block = NSTextBlock()
            block.setWidth(2, type: .absoluteValueType, for: .border, edge: .minX)
            block.setBorderColor(hairlineColor, for: .minX)
            block.setWidth(10, type: .absoluteValueType, for: .padding, edge: .minX)
            style.textBlocks = [block] + style.textBlocks
            if NSMaxRange(paragraph) >= ns.length {
                applyBodyRhythm(style, after: after)
            }
            string.addAttribute(.paragraphStyle, value: style, range: paragraph)
            location = NSMaxRange(paragraph)
        }
        return string
    }

    private static func divider(after: CGFloat) -> NSAttributedString {
        let block = NSTextBlock()
        block.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY)
        block.setBorderColor(hairlineColor, for: .maxY)
        block.setWidth(4, type: .absoluteValueType, for: .padding, edge: .minY)
        block.setWidth(4, type: .absoluteValueType, for: .padding, edge: .maxY)
        let line = NSMutableAttributedString(string: " ", attributes: [
            .font: NSFont.systemFont(ofSize: 4),
            .foregroundColor: NSColor.clear
        ])
        return styled(line) { style in
            style.textBlocks = [block]
            style.paragraphSpacing = after
        }
    }

    private static func styled(
        _ string: NSAttributedString,
        configure: (NSMutableParagraphStyle) -> Void
    ) -> NSMutableAttributedString {
        let result = string as? NSMutableAttributedString ?? NSMutableAttributedString(attributedString: string)
        guard result.length > 0 else { return result }
        let style = NSMutableParagraphStyle()
        configure(style)
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        return result
    }

    static func markdownString(_ text: String, font: NSFont, color: NSColor) -> NSMutableAttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let attr = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        let ns = NSMutableAttributedString(attr)
        Linkify.apply(to: ns)
        let full = NSRange(location: 0, length: ns.length)
        ns.enumerateAttributes(in: full, options: []) { attributes, range, _ in
            var next = attributes
            let intent = Self.inlineIntent(from: attributes)
            // TextKit maps leftover `.code` intent onto a hidden monospaced face
            // whose CJK glyphs have zero advance, so `"安能"` renders as `""`.
            next.removeValue(forKey: .inlinePresentationIntent)
            if var leftover = intent {
                leftover.remove(.code)
                if !leftover.isEmpty {
                    next[.inlinePresentationIntent] = leftover
                }
            }
            next[.font] = styledFont(base: font, existing: attributes[.font] as? NSFont, intent: intent)
            if intent?.contains(.strikethrough) == true {
                next[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                next[.strikethroughColor] = color
            }
            if attributes[.link] == nil {
                next[.foregroundColor] = color
            } else {
                next[.foregroundColor] = Theme.NS.link
                next[.underlineStyle] = NSUnderlineStyle.single.rawValue
                next[.underlineColor] = Theme.NS.link
                next[.cursor] = NSCursor.pointingHand
            }
            ns.setAttributes(next, range: range)
        }
        return ns
    }

    private static func inlineIntent(from attributes: [NSAttributedString.Key: Any]) -> InlinePresentationIntent? {
        let value = attributes[.inlinePresentationIntent]
        if let intent = value as? InlinePresentationIntent { return intent }
        if let raw = value as? UInt { return InlinePresentationIntent(rawValue: raw) }
        if let number = value as? NSNumber { return InlinePresentationIntent(rawValue: number.uintValue) }
        return nil
    }

    private static func styledFont(
        base: NSFont,
        existing: NSFont?,
        intent: InlinePresentationIntent?
    ) -> NSFont {
        var traits = existing?.fontDescriptor.symbolicTraits.intersection([.bold, .italic]) ?? []
        if let intent {
            if intent.contains(.stronglyEmphasized) { traits.insert(.bold) }
            if intent.contains(.emphasized) { traits.insert(.italic) }
        }
        if intent?.contains(.code) == true {
            let weight: NSFont.Weight = traits.contains(.bold) ? .semibold : .regular
            let mono = NSFont.monospacedSystemFont(ofSize: base.pointSize, weight: weight)
            guard traits.contains(.italic) else { return mono }
            let descriptor = mono.fontDescriptor.withSymbolicTraits(.italic)
            return NSFont(descriptor: descriptor, size: mono.pointSize) ?? mono
        }
        guard !traits.isEmpty else { return base }
        let descriptor = base.fontDescriptor.withSymbolicTraits(traits)
        return NSFont(descriptor: descriptor, size: base.pointSize) ?? base
    }

    private static let bodyFont = NSFont.systemFont(ofSize: 14)
    private static let tableHeaderFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    private static let tableCellFont = NSFont.systemFont(ofSize: 13)

    private static var textColor: NSColor { Theme.NS.text }
    private static var mutedColor: NSColor { Theme.NS.textMuted }
    private static var hairlineColor: NSColor { Theme.NS.hairline }
    private static var faintColor: NSColor { Theme.NS.faint }
    private static var rowLineColor: NSColor { Theme.NS.rowLine }

    private static func applyBodyRhythm(_ style: NSMutableParagraphStyle, after: CGFloat) {
        style.lineSpacing = 4
        style.lineHeightMultiple = 1
        style.paragraphSpacing = after
        style.paragraphSpacingBefore = 0
    }

    private static func headingFont(_ level: Int) -> NSFont {
        let size: CGFloat
        let weight: NSFont.Weight
        switch level {
        case 1:
            size = 20
            weight = .semibold
        case 2:
            size = 17
            weight = .semibold
        case 3:
            size = 15
            weight = .semibold
        default:
            size = 14
            weight = .medium
        }
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        let serif = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
        return NSFont(descriptor: serif, size: size) ?? base
    }
}
