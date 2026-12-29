import AppKit
import ImageIO
import SwiftUI
import XBotCore

struct ChatView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showJumpToBottom = false
    @State private var jumpToBottomToken = 0

    var body: some View {
        let messages = store.visibleMessages
        ChatPane(
            revision: store.contentRevision,
            conversationKey: "\(store.selectedBotID?.uuidString ?? "")-\(store.selectedSessionID ?? "")",
            bottomKey: "\(store.selectedBotID?.uuidString ?? "")-\(store.selectedSessionID ?? "")-\(messages.count)-\(messages.last?.id ?? "")",
            followDraft: store.isSending,
            draftStamp: store.draftText.count + store.draftTools.count,
            jumpToken: jumpToBottomToken,
            scrollLocked: store.hasPendingForm,
            error: store.errorMessage,
            messages: messages,
            showWorking: store.showWorking,
            isLoadingHistory: store.isLoadingHistory,
            showJumpToBottom: showJumpToBottom,
            onJumpVisibilityChange: { visible in
                withAnimation(.easeOut(duration: 0.18)) {
                    showJumpToBottom = visible
                }
            },
            onJump: {
                jumpToBottomToken += 1
            }
        )
        .equatable()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(store.selectedBotID)
        .onChange(of: store.selectedBotID) { _, _ in
            showJumpToBottom = false
        }
        .onChange(of: store.selectedSessionID) { _, _ in
            showJumpToBottom = false
        }
    }
}

private struct ChatPane: View, Equatable {
    var revision: UInt64
    var conversationKey: String
    var bottomKey: String
    var followDraft: Bool
    var draftStamp: Int
    var jumpToken: Int
    var scrollLocked: Bool
    var error: String?
    var messages: [ChatItem]
    var showWorking: Bool
    var isLoadingHistory: Bool
    var showJumpToBottom: Bool
    var onJumpVisibilityChange: (Bool) -> Void
    var onJump: () -> Void

    static func == (lhs: ChatPane, rhs: ChatPane) -> Bool {
        lhs.revision == rhs.revision
            && lhs.conversationKey == rhs.conversationKey
            && lhs.bottomKey == rhs.bottomKey
            && lhs.followDraft == rhs.followDraft
            && lhs.draftStamp == rhs.draftStamp
            && lhs.jumpToken == rhs.jumpToken
            && lhs.scrollLocked == rhs.scrollLocked
            && lhs.error == rhs.error
            && lhs.showWorking == rhs.showWorking
            && lhs.isLoadingHistory == rhs.isLoadingHistory
            && lhs.showJumpToBottom == rhs.showJumpToBottom
    }

    var body: some View {
        VStack(spacing: 0) {
            if let error, !error.isEmpty {
                Text(error)
                    .font(.system(.caption))
                    .foregroundStyle(Theme.textMuted)
                    .padding(.horizontal, 28)
                    .padding(.top, 4)
            }
            if messages.isEmpty {
                if isLoadingHistory {
                    StatusPane(title: "", subtitle: "正在加载对话", showsProgress: true)
                } else {
                    StatusPane(
                        title: "",
                        subtitle: "有什么可以帮你的吗？"
                    )
                }
            } else {
                ChatScroll(
                    conversationKey: conversationKey,
                    bottomKey: bottomKey,
                    followDraft: followDraft,
                    draftStamp: draftStamp,
                    jumpToken: jumpToken,
                    scrollLocked: scrollLocked,
                    contentRevision: revision,
                    onJumpVisibilityChange: onJumpVisibilityChange
                ) {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(messages) { item in
                            MessageRow(item: item, showWorking: showWorking && item.id == "draft")
                                .equatable()
                        }
                    }
                    .padding(.horizontal, 40)
                    .padding(.vertical, 20)
                    .frame(maxWidth: 840, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .overlay(alignment: .bottomTrailing) {
                    if showJumpToBottom && !scrollLocked {
                        JumpToBottomButton(action: onJump)
                            .padding(.trailing, 24)
                            .padding(.bottom, 14)
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    }
                }
            }
        }
    }
}

private struct JumpToBottomButton: View {
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.down")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 34, height: 34)
                .background(hovering ? Theme.selected : Theme.surface, in: Circle())
                .overlay(Circle().strokeBorder(Theme.hairline))
                .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct MessageRow: View, Equatable {
    var item: ChatItem
    var showWorking: Bool
    @State private var hovering = false

    var body: some View {
        switch item.kind {
        case .user(let text):
            HStack(alignment: .bottom, spacing: 0) {
                Spacer(minLength: 80)
                VStack(alignment: .trailing, spacing: 6) {
                    if !item.attachments.isEmpty {
                        AttachmentStrip(files: item.attachments)
                    }
                    if !text.isEmpty {
                        SelectableText(text: text, style: .plain)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    messageMeta(copy: text)
                }
                .onHover { hovering = $0 }
            }
        case .assistant(let text, let tools, let thinking, let incomplete):
            VStack(alignment: .leading, spacing: 10) {
                if showWorking, text.isEmpty, tools.isEmpty, thinking.isEmpty {
                    WorkingHint()
                }
                if !tools.isEmpty || !thinking.isEmpty {
                    ExecutionBlock(tools: tools, thinking: thinking, running: incomplete)
                }
                if !text.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        MarkdownView(text: text, incomplete: incomplete)
                            .equatable()
                        CopyButton(text: text)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .compacted:
            CompactedDivider()
        }
    }

    @ViewBuilder
    private func messageMeta(copy: String) -> some View {
        let stamp = item.sentAt.map { ChatLogic.messageTimeLabel($0) }
        if !copy.isEmpty || (stamp != nil && hovering) {
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                if let stamp, hovering {
                    Text(stamp)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textMuted)
                        .accessibilityLabel("发送于 \(stamp)")
                }
                if !copy.isEmpty {
                    CopyButton(text: copy)
                }
            }
            .frame(height: 22, alignment: .trailing)
            .animation(.easeOut(duration: 0.12), value: hovering)
        }
    }

    static func == (lhs: MessageRow, rhs: MessageRow) -> Bool {
        lhs.showWorking == rhs.showWorking
            && lhs.item.id == rhs.item.id
            && lhs.item.attachments == rhs.item.attachments
            && lhs.item.sentAt == rhs.item.sentAt
            && kindsMatch(lhs.item.kind, rhs.item.kind)
    }

    private static func kindsMatch(_ lhs: ChatItem.Kind, _ rhs: ChatItem.Kind) -> Bool {
        switch (lhs, rhs) {
        case (.user(let a), .user(let b)):
            return a == b
        case (.compacted, .compacted):
            return true
        case (.assistant(let aText, let aTools, let aThinking, let aIncomplete),
              .assistant(let bText, let bTools, let bThinking, let bIncomplete)):
            return aText == bText
                && aThinking == bThinking
                && aIncomplete == bIncomplete
                && toolsMatch(aTools, bTools)
        default:
            return false
        }
    }

    private static func toolsMatch(_ lhs: [ToolItem], _ rhs: [ToolItem]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (a, b) in zip(lhs, rhs) {
            if a.id != b.id
                || a.name != b.name
                || a.status != b.status
                || a.detail != b.detail
                || a.input.utf8.count != b.input.utf8.count
                || a.output.utf8.count != b.output.utf8.count {
                return false
            }
        }
        return true
    }
}

private struct WorkingHint: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Text("思考中")
                .font(.system(.callout, design: .serif))
                .foregroundStyle(Theme.textMuted)
                .opacity(reduceMotion ? 1 : 0.45 + 0.55 * (0.5 + 0.5 * sin(t * .pi)))
                .frame(minHeight: 24, alignment: .leading)
        }
        .accessibilityLabel("思考中")
    }
}

private struct CompactedDivider: View {
    var body: some View {
        HStack(spacing: 12) {
            line
            Text("Compacted")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textMuted)
            line
        }
        .padding(.vertical, 6)
        .accessibilityLabel("上下文已压缩")
    }

    private var line: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(height: 1)
    }
}

/// Native NSTextView so drag-select can cross wrapped lines inside ScrollView.
struct SelectableText: View {
    enum Style: Hashable {
        case plain
        case prose
        case table
    }

    var text: String
    var style: Style = .plain
    var attributed: NSAttributedString? = nil
    var minWidth: CGFloat? = nil

    var body: some View {
        let view = SelectableTextView(text: text, style: style, attributed: attributed, minWidth: minWidth)
        switch style {
        case .table:
            view.frame(minWidth: minWidth, maxWidth: minWidth, alignment: .leading)
        case .plain:
            view.clipped()
        case .prose:
            view
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()
        }
    }
}

private struct SelectableTextView: NSViewRepresentable {
    var text: String
    var style: SelectableText.Style
    var attributed: NSAttributedString?
    var minWidth: CGFloat? = nil

    func makeNSView(context: Context) -> TextHost {
        let tv = FittingTextView(usingTextLayoutManager: false)
        tv.drawsBackground = false
        tv.backgroundColor = .clear
        tv.isEditable = false
        tv.isSelectable = true
        tv.isRichText = true
        tv.importsGraphics = false
        tv.allowsUndo = false
        tv.isHorizontallyResizable = false
        tv.isVerticallyResizable = false
        tv.autoresizingMask = []
        tv.clipsToBounds = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.heightTracksTextView = false
        tv.textContainer?.lineBreakMode = .byWordWrapping
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.font = Self.bodyFont
        tv.textColor = Theme.NS.text
        tv.linkTextAttributes = [
            .foregroundColor: Theme.NS.link,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .underlineColor: Theme.NS.link,
            .cursor: NSCursor.pointingHand
        ]
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.enabledTextCheckingTypes = 0
        return TextHost(textView: tv)
    }

    func updateNSView(_ host: TextHost, context: Context) {
        apply(host.textView)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView host: TextHost, context: Context) -> CGSize? {
        apply(host.textView)
        let tv = host.textView
        let width: CGFloat
        let string = tv.attributedString()
        if style == .table {
            width = ceil(minWidth ?? TextMeasureCache.width(for: text) ?? 1)
        } else if style == .plain {
            let cacheKey = "plain\u{0}\(text)"
            let natural = max(ceil(TextMeasureCache.width(for: cacheKey) ?? Self.measureWidth(string)), 1)
            TextMeasureCache.setWidth(natural, for: cacheKey)
            if let available = proposal.width, available.isFinite, available > 1, available <= 4000 {
                width = min(floor(available), natural)
            } else {
                width = natural
            }
        } else {
            let raw = proposal.width ?? host.bounds.width
            if !raw.isFinite || raw <= 1 || raw > 4000 {
                return CGSize(width: max(host.bounds.width, 1), height: max(host.measuredHeight, 18))
            }
            width = floor(raw)
        }
        let key = TextMeasureCache.MeasureKey(text: text, width: width, style: style)
        if let cached = TextMeasureCache.height(for: key) {
            host.measuredHeight = cached
            return CGSize(width: width, height: cached)
        }
        let height = Self.measure(
            string,
            width: width,
            extra: 2,
            wrapping: true
        )
        TextMeasureCache.setHeight(height, for: key)
        host.measuredHeight = height
        if style == .table, minWidth == nil {
            TextMeasureCache.setWidth(Self.measureWidth(string), for: text)
        }
        return CGSize(width: width, height: height)
    }

    static func measure(
        _ string: NSAttributedString,
        width: CGFloat,
        extra: CGFloat = 2,
        wrapping: Bool = true
    ) -> CGFloat {
        guard string.length > 0, width > 1 else { return 18 }
        let storage = NSTextStorage(attributedString: string)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.lineBreakMode = wrapping ? .byWordWrapping : .byClipping
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        return max(ceil(used.maxY) + extra, 18)
    }

    static func measureWidth(_ string: NSAttributedString) -> CGFloat {
        guard string.length > 0 else { return 1 }
        let storage = NSTextStorage(attributedString: string)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 10_000, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        return ceil(max(layout.usedRect(for: container).maxX, 1))
    }

    private func apply(_ tv: FittingTextView) {
        let font = Self.bodyFont
        let color = Theme.NS.text

        tv.tableMinWidth = style == .table ? minWidth : nil
        tv.textContainer?.lineBreakMode = .byWordWrapping
        guard tv.sourceText != text || tv.sourceStyle != style else {
            if style == .plain, tv.hasLinks != true {
                tv.font = font
                tv.textColor = color
            }
            return
        }

        tv.sourceText = text
        tv.sourceStyle = style
        tv.hasLinks = nil
        switch style {
        case .plain:
            let ns = NSMutableAttributedString(string: text, attributes: [
                .font: font,
                .foregroundColor: color,
            ])
            let linked = Linkify.apply(to: ns)
            tv.isRichText = linked
            tv.hasLinks = linked
            if linked {
                tv.textStorage?.setAttributedString(ns)
            } else {
                tv.string = text
                tv.font = font
                tv.textColor = color
            }
        case .prose, .table:
            tv.isRichText = true
            if let attributed {
                tv.textStorage?.setAttributedString(attributed)
            } else {
                tv.string = text
            }
        }
    }

    private static let bodyFont = NSFont.systemFont(ofSize: 14)
}

private final class TextHost: NSView {
    let textView: FittingTextView
    var measuredHeight: CGFloat = 18

    init(textView: FittingTextView) {
        self.textView = textView
        super.init(frame: .zero)
        clipsToBounds = false
        wantsLayer = true
        addSubview(textView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        if textView.frame != bounds {
            textView.frame = bounds
        }
        let width = max(bounds.width, textView.tableMinWidth ?? 0, 1)
        if textView.textContainer?.containerSize.width != width {
            textView.textContainer?.containerSize = NSSize(
                width: width,
                height: CGFloat.greatestFiniteMagnitude
            )
        }
        let table = textView.sourceStyle == .table
        let radius: CGFloat = table ? 12 : 0
        if layer?.cornerRadius != radius {
            layer?.cornerRadius = radius
            layer?.cornerCurve = .continuous
            layer?.masksToBounds = table
        }
    }
}

private enum TextMeasureCache {
    struct MeasureKey: Hashable {
        var text: String
        var width: CGFloat
        var style: SelectableText.Style
    }

    private static let heightCache: NSCache<NSString, NSNumber> = {
        let cache = NSCache<NSString, NSNumber>()
        cache.countLimit = 800
        return cache
    }()
    private static let widthCache: NSCache<NSString, NSNumber> = {
        let cache = NSCache<NSString, NSNumber>()
        cache.countLimit = 200
        return cache
    }()

    private static func heightKey(_ key: MeasureKey) -> NSString {
        "\(key.style)-\(key.width)-\(key.text)" as NSString
    }

    static func height(for key: MeasureKey) -> CGFloat? {
        heightCache.object(forKey: heightKey(key)).map { CGFloat(truncating: $0) }
    }

    static func setHeight(_ value: CGFloat, for key: MeasureKey) {
        heightCache.setObject(NSNumber(value: value), forKey: heightKey(key))
    }

    static func width(for text: String) -> CGFloat? {
        widthCache.object(forKey: text as NSString).map { CGFloat(truncating: $0) }
    }

    static func setWidth(_ value: CGFloat, for text: String) {
        widthCache.setObject(NSNumber(value: value), forKey: text as NSString)
    }
}

private final class FittingTextView: NSTextView {
    var sourceText = ""
    var sourceStyle: SelectableText.Style?
    var tableMinWidth: CGFloat?
    private var selectionAnchor = NSRange(location: 0, length: 0)
    private var hoverTracking: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// `.inVisibleRect` keeps the area in sync while scrolling, so it is installed once.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard hoverTracking == nil else { return }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        hoverTracking = area
        addTrackingArea(area)
    }

    override func mouseMoved(with event: NSEvent) {
        updateLinkCursor(at: convert(event.locationInWindow, from: nil))
    }

    override func cursorUpdate(with event: NSEvent) {
        updateLinkCursor(at: convert(event.locationInWindow, from: nil))
    }

    var hasLinks: Bool?

    private var containsLinks: Bool {
        if let hasLinks { return hasLinks }
        var found = false
        if let storage = textStorage, storage.length > 0 {
            storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { value, _, stop in
                if value != nil {
                    found = true
                    stop.pointee = true
                }
            }
        }
        hasLinks = found
        return found
    }

    override func scrollWheel(with event: NSEvent) {
        enclosingScrollView?.scrollWheel(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if chatScrollView?.handleNavigationKey(event) == true { return }
        super.keyDown(with: event)
    }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(NSResponder.moveToBeginningOfDocument(_:)),
             #selector(NSResponder.scrollToBeginningOfDocument(_:)),
             #selector(NSResponder.moveToBeginningOfLine(_:)):
            if chatScrollView?.scrollHome() == true { return }
        case #selector(NSResponder.moveToEndOfDocument(_:)),
             #selector(NSResponder.scrollToEndOfDocument(_:)),
             #selector(NSResponder.moveToEndOfLine(_:)):
            if chatScrollView?.scrollEnd() == true { return }
        default:
            break
        }
        super.doCommand(by: selector)
    }

    private var chatScrollView: ChatNSScrollView? {
        var view: NSView? = self
        while let current = view {
            if let scroll = current as? ChatNSScrollView { return scroll }
            view = current.superview
        }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        let index = characterIndex(at: point)
        let clicks = event.clickCount

        if event.modifierFlags.contains(.shift) {
            setSelectedRange(union(selectionAnchor, NSRange(location: index, length: 0)))
        } else if clicks >= 3 {
            selectionAnchor = paragraphRange(at: index)
            setSelectedRange(selectionAnchor)
        } else if clicks == 2 {
            selectionAnchor = wordRange(at: index)
            setSelectedRange(selectionAnchor)
        } else {
            selectionAnchor = NSRange(location: index, length: 0)
            setSelectedRange(selectionAnchor)
        }

        while let next = window?.nextEvent(
            matching: [.leftMouseDragged, .leftMouseUp],
            until: .distantFuture,
            inMode: .eventTracking,
            dequeue: true
        ) {
            let nextPoint = convert(next.locationInWindow, from: nil)
            let nextIndex = characterIndex(at: nextPoint)
            if next.type == .leftMouseUp {
                if selectedRange().length == 0 {
                    openLink(at: nextPoint)
                }
                super.mouseUp(with: next)
                break
            }

            let current: NSRange
            if clicks >= 3 {
                current = paragraphRange(at: nextIndex)
            } else if clicks == 2 {
                current = wordRange(at: nextIndex)
            } else {
                current = NSRange(location: nextIndex, length: 0)
            }
            setSelectedRange(union(selectionAnchor, current))
        }
    }

    override func clicked(onLink link: Any, at charIndex: Int) {
        open(link)
    }

    override func copy(_ sender: Any?) {
        if sourceStyle == .table, let tsv = selectedTablePlainText() {
            let board = NSPasteboard.general
            board.clearContents()
            board.setString(tsv, forType: .string)
            return
        }
        super.copy(sender)
    }

    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard sourceStyle == .table, let tsv = selectedTablePlainText() else {
            return super.writeSelection(to: pboard, types: types)
        }
        let remaining = types.filter { $0 != .string }
        let ok = remaining.isEmpty ? true : super.writeSelection(to: pboard, types: remaining)
        pboard.setString(tsv, forType: .string)
        return ok
    }

    private func updateLinkCursor(at point: NSPoint) {
        if containsLinks, link(at: point) != nil {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.iBeam.set()
        }
    }

    private func link(at point: NSPoint) -> Any? {
        guard let layout = layoutManager, let container = textContainer, let storage = textStorage else {
            return nil
        }
        let length = storage.length
        guard length > 0 else { return nil }

        let origin = textContainerOrigin
        let location = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        var fraction: CGFloat = 1
        let glyphIndex = layout.glyphIndex(for: location, in: container, fractionOfDistanceThroughGlyph: &fraction)
        guard glyphIndex < layout.numberOfGlyphs else { return nil }

        let used = layout.lineFragmentUsedRect(forGlyphAt: glyphIndex, effectiveRange: nil, withoutAdditionalLayout: true)
        guard used.insetBy(dx: -2, dy: -3).contains(location) else { return nil }

        let charIndex = layout.characterIndexForGlyph(at: glyphIndex)
        guard charIndex < length else { return nil }
        return storage.attribute(.link, at: charIndex, effectiveRange: nil)
    }

    private func openLink(at point: NSPoint) {
        if let value = link(at: point) {
            open(value)
        }
    }

    private func open(_ link: Any) {
        if let url = link as? URL {
            NSWorkspace.shared.open(url)
        } else if let value = link as? String, let url = URL(string: value) {
            NSWorkspace.shared.open(url)
        }
    }

    private func characterIndex(at point: NSPoint) -> Int {
        let index = characterIndexForInsertion(at: point)
        let length = (string as NSString).length
        if index == NSNotFound { return length }
        return min(max(index, 0), length)
    }

    private func wordRange(at index: Int) -> NSRange {
        let ns = attributedString()
        guard ns.length > 0 else { return NSRange(location: 0, length: 0) }
        return ns.doubleClick(at: min(max(index, 0), ns.length - 1))
    }

    private func paragraphRange(at index: Int) -> NSRange {
        let ns = string as NSString
        let length = ns.length
        guard length > 0 else { return NSRange(location: 0, length: 0) }
        return ns.paragraphRange(for: NSRange(location: min(max(index, 0), length - 1), length: 0))
    }

    private func union(_ a: NSRange, _ b: NSRange) -> NSRange {
        let start = min(a.location, b.location)
        let end = max(NSMaxRange(a), NSMaxRange(b))
        return NSRange(location: start, length: end - start)
    }

    private func selectedTablePlainText() -> String? {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else { return nil }
        let ns = storage.string as NSString
        var byRow: [Int: [Int: String]] = [:]
        var location = 0
        while location < ns.length {
            let paragraph = ns.paragraphRange(for: NSRange(location: location, length: 0))
            if NSIntersectionRange(paragraph, range).length > 0 {
                var effective = NSRange()
                if let style = storage.attribute(
                    .paragraphStyle,
                    at: paragraph.location,
                    effectiveRange: &effective
                ) as? NSParagraphStyle,
                   let block = style.textBlocks.compactMap({ $0 as? NSTextTableBlock }).first {
                    var text = ns.substring(with: paragraph)
                    if text.hasSuffix("\n") { text.removeLast() }
                    text = text
                        .replacingOccurrences(of: "\u{00a0}", with: "")
                        .replacingOccurrences(of: "\t", with: " ")
                        .trimmingCharacters(in: .whitespaces)
                    if text == " " { text = "" }
                    byRow[block.startingRow, default: [:]][block.startingColumn] = text
                }
            }
            let next = NSMaxRange(paragraph)
            if next <= location { break }
            location = next
        }
        guard !byRow.isEmpty else { return nil }
        let minColumn = byRow.values.flatMap(\.keys).min() ?? 0
        let maxColumn = byRow.values.flatMap(\.keys).max() ?? 0
        return byRow.keys.sorted().map { row in
            (minColumn...maxColumn).map { column in
                byRow[row]?[column] ?? ""
            }.joined(separator: "\t")
        }.joined(separator: "\n")
    }
}

private struct ChatScroll<Content: View>: NSViewRepresentable {
    var conversationKey: String
    var bottomKey: String
    var followDraft: Bool
    var draftStamp: Int
    var jumpToken: Int
    var scrollLocked: Bool
    var contentRevision: UInt64
    var onJumpVisibilityChange: (Bool) -> Void
    @ViewBuilder var content: Content
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var flights: ImageFlightStore
    @Environment(\.openImagePreview) private var openImagePreview

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> ChatNSScrollView {
        let scroll = ChatNSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = NSScroller.preferredScrollerStyle
        scroll.verticalScrollElasticity = .allowed
        scroll.horizontalScrollElasticity = .none
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = .init()
        scroll.usesPredominantAxisScrolling = true
        scroll.allowsMagnification = false
        scroll.wantsLayer = true
        let clip = FlippedClipView()
        clip.drawsBackground = false
        clip.postsBoundsChangedNotifications = true
        clip.wantsLayer = true
        scroll.contentView = clip
        let heightSink = ChatHeightSink()
        let document = ChatDocumentView(rootView: wrapped(content, heightSink: heightSink), heightSink: heightSink)
        document.postsFrameChangedNotifications = true
        heightSink.onChange = { [weak scroll] height in
            scroll?.applyContentHeight(height)
        }
        scroll.documentView = document
        scroll.document = document
        context.coordinator.document = document
        context.coordinator.observe(scroll)
        return scroll
    }

    /// Scrolling moves the inner hosting view, which re-triggers root layout every frame.
    /// Answering here keeps SwiftUI from an Auto Layout fitting pass over the whole document.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ChatNSScrollView, context: Context) -> CGSize? {
        func resolve(_ value: CGFloat?, fallback: CGFloat) -> CGFloat {
            guard let value, value.isFinite else { return fallback }
            return max(value, 0)
        }
        return CGSize(
            width: resolve(proposal.width, fallback: 320),
            height: resolve(proposal.height, fallback: 200)
        )
    }

    func updateNSView(_ scroll: ChatNSScrollView, context: Context) {
        guard let document = context.coordinator.document else { return }
        context.coordinator.onJumpVisibilityChange = onJumpVisibilityChange
        scroll.scrollLocked = scrollLocked
        scroll.hasVerticalScroller = !scrollLocked
        scroll.verticalScrollElasticity = scrollLocked ? .none : .allowed
        if scrollLocked {
            scroll.stopSmoothScroll()
        }
        let switched = context.coordinator.lastConversationKey != conversationKey
        let jump = context.coordinator.lastBottomKey != bottomKey
        let follow = followDraft && context.coordinator.lastDraftStamp != draftStamp && context.coordinator.nearBottom
        let replyFinished = context.coordinator.lastFollowDraft && !followDraft
        let contentChanged = switched || context.coordinator.lastContentRevision != contentRevision
        context.coordinator.lastConversationKey = conversationKey
        context.coordinator.lastBottomKey = bottomKey
        context.coordinator.lastDraftStamp = draftStamp
        context.coordinator.lastFollowDraft = followDraft
        context.coordinator.lastContentRevision = contentRevision
        if switched || jump || follow {
            context.coordinator.pinToBottom = true
        }
        scroll.pinToBottom = context.coordinator.pinToBottom
        if contentChanged {
            document.controller.rootView = wrapped(content, heightSink: document.heightSink)
            scroll.syncDocument(force: true)
        }
        if switched || replyFinished {
            DispatchQueue.main.async { [weak scroll] in
                scroll?.flashScrollers()
            }
        }
        if context.coordinator.lastJumpToken != jumpToken {
            context.coordinator.lastJumpToken = jumpToken
            if !switched && !jump {
                context.coordinator.animateToBottom(scroll)
                return
            }
        }
        if context.coordinator.pinToBottom, contentChanged || switched {
            context.coordinator.stickToBottom(scroll)
        }
        context.coordinator.updateJumpVisibility(scroll)
    }

    private func wrapped(_ content: Content, heightSink: ChatHeightSink) -> AnyView {
        AnyView(
            content
                .environmentObject(store)
                .environmentObject(flights)
                .environment(\.openImagePreview, openImagePreview)
                .fixedSize(horizontal: false, vertical: true)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: ChatHeightKey.self, value: proxy.size.height)
                    }
                )
                .onPreferenceChange(ChatHeightKey.self, perform: heightSink.update)
                .frame(maxWidth: .infinity, alignment: .top)
        )
    }

    final class Coordinator {
        var document: ChatDocumentView?
        var lastConversationKey = ""
        var lastBottomKey = ""
        var lastDraftStamp = 0
        var lastFollowDraft = false
        var nearBottom = true
        var pinToBottom = true
        var applyingScroll = false
        var lastJumpToken = 0
        var lastContentRevision: UInt64 = 0
        var onJumpVisibilityChange: ((Bool) -> Void)?
        private var jumpVisible: Bool?
        private var animatingToBottom = false
        private var animationGeneration = 0
        private var generation = 0
        private var observers: [NSObjectProtocol] = []

        private let jumpThreshold: CGFloat = 360

        func observe(_ scroll: ChatNSScrollView) {
            scroll.onTile = { [weak self, weak scroll] in
                guard let self, let scroll else { return }
                self.updateJumpVisibility(scroll)
            }
            scroll.onUserScroll = { [weak self, weak scroll] in
                guard let self else { return }
                self.pinToBottom = false
                scroll?.pinToBottom = false
                if self.animatingToBottom {
                    self.animatingToBottom = false
                    self.animationGeneration += 1
                }
            }
            scroll.onAnimateHome = { [weak self, weak scroll] in
                guard let self, let scroll else { return }
                self.animateToTop(scroll)
            }
            scroll.onAnimateEnd = { [weak self, weak scroll] in
                guard let self, let scroll else { return }
                self.animateToBottom(scroll)
            }
            observers.append(
                NotificationCenter.default.addObserver(
                    forName: NSView.boundsDidChangeNotification,
                    object: scroll.contentView,
                    queue: .main
                ) { [weak self, weak scroll] _ in
                    guard let self, let scroll else { return }
                    self.updateJumpVisibility(scroll)
                    guard !self.applyingScroll, !self.animatingToBottom else { return }
                    let clip = scroll.contentView.bounds
                    let document = scroll.documentView?.bounds.height ?? 0
                    self.nearBottom = document - clip.maxY < 120
                    if !self.nearBottom {
                        self.pinToBottom = false
                        scroll.pinToBottom = false
                    }
                }
            )
            observers.append(
                NotificationCenter.default.addObserver(
                    forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                    object: nil,
                    queue: .main
                ) { [weak scroll] _ in
                    guard let scroll else { return }
                    scroll.scrollerStyle = NSScroller.preferredScrollerStyle
                    scroll.tile()
                    scroll.syncDocument(force: true)
                }
            )
            observers.append(
                NotificationCenter.default.addObserver(
                    forName: NSView.frameDidChangeNotification,
                    object: scroll.documentView,
                    queue: .main
                ) { [weak self, weak scroll] _ in
                    guard let self, let scroll else { return }
                    guard self.pinToBottom, !self.applyingScroll, !self.animatingToBottom else {
                        self.updateJumpVisibility(scroll)
                        return
                    }
                    self.stickToBottom(scroll)
                }
            )
        }

        func updateJumpVisibility(_ scroll: ChatNSScrollView) {
            let clip = scroll.contentView.bounds
            let document = scroll.documentView?.bounds.height ?? 0
            let visible = !animatingToBottom && clip.height > 1 && document - clip.maxY > jumpThreshold
            guard visible != jumpVisible else { return }
            jumpVisible = visible
            DispatchQueue.main.async { [weak self] in
                guard let self, self.jumpVisible == visible else { return }
                self.onJumpVisibilityChange?(visible)
            }
        }

        func animateToTop(_ scroll: ChatNSScrollView) {
            animate(scroll, pin: false) { _ in .zero }
        }

        func animateToBottom(_ scroll: ChatNSScrollView) {
            animate(scroll, pin: true) { clip in
                let height = scroll.documentView?.bounds.height ?? 0
                return NSPoint(x: 0, y: max(height - clip.bounds.height, 0))
            }
        }

        private func animate(_ scroll: ChatNSScrollView, pin: Bool, target: (NSClipView) -> NSPoint) {
            scroll.stopSmoothScroll()
            scroll.layoutSubtreeIfNeeded()
            scroll.syncDocument(force: true)
            let clip = scroll.contentView
            let target = target(clip)
            animatingToBottom = true
            animationGeneration += 1
            let token = animationGeneration
            updateJumpVisibility(scroll)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.28
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                context.allowsImplicitAnimation = true
                clip.animator().setBoundsOrigin(target)
                scroll.reflectScrolledClipView(clip)
            } completionHandler: { [weak self, weak scroll] in
                guard let self, let scroll, self.animationGeneration == token else { return }
                self.animatingToBottom = false
                self.pinToBottom = pin
                scroll.pinToBottom = pin
                self.nearBottom = pin
                if pin {
                    self.stickToBottom(scroll)
                }
                self.updateJumpVisibility(scroll)
            }
        }

        func stickToBottom(_ scroll: ChatNSScrollView) {
            pinToBottom = true
            scroll.pinToBottom = true
            applyingScroll = true
            scroll.scrollToBottom()
            applyingScroll = false
            nearBottom = true
            updateJumpVisibility(scroll)
            generation += 1
            let token = generation
            DispatchQueue.main.async { [weak self, weak scroll] in
                guard let self, let scroll, self.pinToBottom, self.generation == token else { return }
                self.applyingScroll = true
                scroll.scrollToBottom()
                self.applyingScroll = false
                self.nearBottom = true
                self.updateJumpVisibility(scroll)
            }
        }

        deinit {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
        }
    }
}

private final class ChatNSScrollView: NSScrollView {
    weak var document: ChatDocumentView?
    var onUserScroll: (() -> Void)?
    var onAnimateHome: (() -> Void)?
    var onAnimateEnd: (() -> Void)?
    var onTile: (() -> Void)?
    var scrollLocked = false
    var pinToBottom = true
    private var lastWidth: CGFloat = 0
    private var keyMonitor: Any?

    override func tile() {
        super.tile()
        syncDocument(force: false)
        onTile?()
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        syncDocument(force: true)
    }

    private var hoverArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard hoverArea == nil else { return }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        flashScrollers()
    }

    private var lastVerticalScroll: CFTimeInterval = 0
    private var wheelAxis = WheelAxis.undecided

    private enum WheelAxis {
        case undecided
        case vertical
        case horizontal
    }

    /// The position is pinned or reset on every conversation switch, so restoring it is useless,
    /// and invalidating on each scroll step schedules a costly window-state flush.
    override func invalidateRestorableState() {}

    override func scrollWheel(with event: NSEvent) {
        if scrollLocked { return }
        onUserScroll?()
        if abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) || !event.momentumPhase.isEmpty {
            lastVerticalScroll = CACurrentMediaTime()
        }
        wheelSmoother.scrollView = self
        if wheelSmoother.handle(event) { return }
        wheelSmoother.stop()
        super.scrollWheel(with: event)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            stopSmoothScroll()
            removeKeyMonitor()
            wheelAxis = .undecided
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installKeyMonitor()
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        guard window != nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.handleNavigationKey(event) else { return event }
            return nil
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    @discardableResult
    func handleNavigationKey(_ event: NSEvent) -> Bool {
        guard !scrollLocked, event.window === window else { return false }
        if let responder = window?.firstResponder {
            if responder is NSTextField { return false }
            if let text = responder as? NSTextView, text.isEditable || text.hasMarkedText() {
                return false
            }
        }
        let flags = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.function, .numericPad, .capsLock])
        guard flags.isEmpty else { return false }
        switch event.specialKey {
        case .home:
            return scrollHome()
        case .end:
            return scrollEnd()
        default:
            break
        }
        switch event.keyCode {
        case 115:
            return scrollHome()
        case 119:
            return scrollEnd()
        default:
            return false
        }
    }

    @discardableResult
    func scrollHome() -> Bool {
        if let onAnimateHome {
            onAnimateHome()
        } else {
            onUserScroll?()
            scrollToTop()
        }
        return true
    }

    @discardableResult
    func scrollEnd() -> Bool {
        if let onAnimateEnd {
            onAnimateEnd()
        } else {
            scrollToBottom()
        }
        return true
    }

    private let wheelSmoother = VerticalWheelSmoother()

    func stopSmoothScroll() {
        wheelSmoother.stop()
    }

    /// Hit-testing the whole SwiftUI document is expensive, and while scrolling AppKit does it
    /// for every wheel event plus every frame's cursor update. Vertical scrolls end up here anyway;
    /// horizontal ones still reach nested code/table scrollers, and clicks always hit-test normally.
    ///
    /// Trackpads mix X/Y deltas and emit `mayBegin` with zeros, so a per-event `dy > dx` check
    /// keeps falling into code/table trees. Lock the axis for the whole gesture instead.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard frame.contains(point) else { return super.hitTest(point) }
        let event = NSApp.currentEvent
        if let event, event.type == .scrollWheel {
            if claimsVerticalWheel(event) {
                lastVerticalScroll = CACurrentMediaTime()
                return self
            }
            return super.hitTest(point)
        }
        if CACurrentMediaTime() - lastVerticalScroll < 0.3, !Self.isButtonEvent(event) {
            return self
        }
        return super.hitTest(point)
    }

    private func claimsVerticalWheel(_ event: NSEvent) -> Bool {
        let phase = event.phase
        let momentum = event.momentumPhase
        if phase.contains(.began) || phase.contains(.mayBegin) {
            wheelAxis = .undecided
        }
        if momentum.contains(.ended) || momentum.contains(.cancelled) || phase.contains(.cancelled) {
            let claim = wheelAxis != .horizontal
            wheelAxis = .undecided
            return claim
        }

        // Discrete mouse wheels have no gesture phases.
        if phase.isEmpty && momentum.isEmpty {
            return abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX)
        }

        if wheelAxis == .horizontal {
            return false
        }

        let dx = abs(event.scrollingDeltaX)
        let dy = abs(event.scrollingDeltaY)
        if dx > dy * 1.35, dx > 1 {
            wheelAxis = .horizontal
            return false
        }
        if dy > dx, dy > 0.5 {
            wheelAxis = .vertical
        }
        return true
    }

    private static func isButtonEvent(_ event: NSEvent?) -> Bool {
        switch event?.type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged,
             .rightMouseDown, .rightMouseUp, .rightMouseDragged,
             .otherMouseDown, .otherMouseUp, .otherMouseDragged:
            return true
        default:
            return false
        }
    }

    func scrollToTop() {
        stopSmoothScroll()
        layoutSubtreeIfNeeded()
        syncDocument(force: true)
        let clip = contentView
        clip.setBoundsOrigin(.zero)
        reflectScrolledClipView(clip)
    }

    func scrollToBottom() {
        stopSmoothScroll()
        layoutSubtreeIfNeeded()
        syncDocument(force: true)
        let clip = contentView
        let height = documentView?.bounds.height ?? 0
        let y = max(height - clip.bounds.height, 0)
        clip.setBoundsOrigin(NSPoint(x: 0, y: y))
        reflectScrolledClipView(clip)
    }

    func applyContentHeight(_ height: CGFloat) {
        guard document != nil else { return }
        let width = floor(max(contentView.bounds.width, 1))
        lastWidth = width
        let frame = NSRect(x: 0, y: 0, width: width, height: max(ceil(height), 1))
        setDocumentFrame(frame)
    }

    func syncDocument(force: Bool) {
        guard let document else { return }
        let width = floor(max(contentView.bounds.width, 1))
        if !force, abs(width - lastWidth) < 0.5, document.frame.width > 1 {
            return
        }
        lastWidth = width
        let height = document.measuredHeight(for: width)
        document.heightSink.lastHeight = height
        setDocumentFrame(NSRect(x: 0, y: 0, width: width, height: height))
    }

    private func setDocumentFrame(_ frame: NSRect) {
        guard let document, document.frame != frame else { return }
        let origin = contentView.bounds.origin
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        document.frame = frame
        let maxY = max(frame.height - contentView.bounds.height, 0)
        let y = pinToBottom ? maxY : min(max(origin.y, 0), maxY)
        contentView.setBoundsOrigin(NSPoint(x: origin.x, y: y))
        CATransaction.commit()
        reflectScrolledClipView(contentView)
    }
}

private struct ChatHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private final class ChatHeightSink {
    var lastHeight: CGFloat = 0
    var onChange: ((CGFloat) -> Void)?

    func update(_ height: CGFloat) {
        let next = max(ceil(height), 1)
        guard abs(next - lastHeight) > 0.5 else { return }
        lastHeight = next
        onChange?(next)
    }
}

private final class FlippedClipView: NSClipView {
    override var isFlipped: Bool { true }

    override func invalidateRestorableState() {}
}

private final class ChatDocumentView: NSView {
    let controller: NSHostingController<AnyView>
    let heightSink: ChatHeightSink

    override var isFlipped: Bool { true }

    init(rootView: AnyView, heightSink: ChatHeightSink) {
        self.heightSink = heightSink
        controller = NSHostingController(rootView: rootView)
        super.init(frame: .zero)
        wantsLayer = true
        controller.sizingOptions = []
        let hosted = controller.view
        hosted.wantsLayer = true
        hosted.clipsToBounds = false
        addSubview(hosted)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        guard controller.view.frame != bounds else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        controller.view.frame = bounds
        CATransaction.commit()
    }

    func measuredHeight(for width: CGFloat) -> CGFloat {
        let size = controller.sizeThatFits(
            in: NSSize(width: max(width, 1), height: CGFloat.greatestFiniteMagnitude)
        )
        return max(ceil(size.height), 1)
    }
}

private struct AttachmentStrip: View {
    var files: [ChatAttachment]
    @Environment(\.openImagePreview) private var openImagePreview
    @EnvironmentObject private var flights: ImageFlightStore

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            let images = files.filter(\.isImage)
            let others = files.filter { !$0.isImage }
            if !images.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(images.enumerated()), id: \.element.id) { index, file in
                        Button {
                            openImagePreview(
                                ImagePreviewRequest(
                                    images: images,
                                    index: index,
                                    origin: flights.origin(for: file.id)
                                )
                            )
                        } label: {
                            AttachmentPreview(file: file, size: 88)
                        }
                        .buttonStyle(.plain)
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contextMenu {
                            Button("复制") {
                                AttachmentImage.copy(file)
                            }
                        }
                        .accessibilityLabel("预览")
                    }
                }
            }
            ForEach(others) { file in
                HStack(spacing: 6) {
                    AttachmentPreview(file: file, size: 22)
                    Text(file.name)
                        .font(.system(size: 12))
                        .lineLimit(1)
                }
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Theme.surfaceRaised, in: Capsule())
            }
        }
    }
}

enum AttachmentImage {
    private static let cache = NSCache<NSString, NSImage>()
    private static let thumbCache = NSCache<NSString, NSImage>()

    static func load(_ file: ChatAttachment) -> NSImage? {
        let key = file.uri as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = decode(file) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    static func thumbnail(_ file: ChatAttachment, size: CGFloat) -> NSImage? {
        let pixels = max(Int(ceil(size * (NSScreen.main?.backingScaleFactor ?? 2))), 1)
        let key = "\(file.uri)#t\(pixels)" as NSString
        if let cached = thumbCache.object(forKey: key) { return cached }
        guard let image = makeThumbnail(file, pixels: pixels) ?? load(file) else { return nil }
        thumbCache.setObject(image, forKey: key)
        return image
    }

    @discardableResult
    static func copy(_ file: ChatAttachment) -> Bool {
        guard let image = load(file) else { return false }
        let board = NSPasteboard.general
        board.clearContents()
        return board.writeObjects([image])
    }

    private static func decode(_ file: ChatAttachment) -> NSImage? {
        if file.uri.hasPrefix("data:"),
           let comma = file.uri.firstIndex(of: ","),
           let data = Data(base64Encoded: String(file.uri[file.uri.index(after: comma)...])) {
            return NSImage(data: data)
        }
        if let url = URL(string: file.uri), url.isFileURL {
            return NSImage(contentsOf: url)
        }
        return nil
    }

    private static func makeThumbnail(_ file: ChatAttachment, pixels: Int) -> NSImage? {
        let source: CGImageSource?
        if file.uri.hasPrefix("data:"),
           let comma = file.uri.firstIndex(of: ","),
           let data = Data(base64Encoded: String(file.uri[file.uri.index(after: comma)...])) {
            source = CGImageSourceCreateWithData(data as CFData, nil)
        } else if let url = URL(string: file.uri), url.isFileURL {
            source = CGImageSourceCreateWithURL(url as CFURL, nil)
        } else {
            source = nil
        }
        guard let source else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}

private struct CopyButton: View {
    var text: String
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                copied = false
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(copied ? Theme.text : Theme.textMuted)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tooltip(copied ? "已复制" : "复制")
    }
}

private struct ExecutionBlock: View {
    var tools: [ToolItem]
    var thinking: String
    var running: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var anchoring = false

    private var failed: Bool {
        ChatLogic.executionFailed(tools)
    }

    private var title: String {
        if running { return "思考中" }
        if failed { return "思考失败" }
        if tools.isEmpty { return "思考过程" }
        return "思考过程 · \(tools.count) 步"
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                anchoring = true
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    if running {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 10, height: 10)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .animation(reduceMotion ? nil : .snappy(duration: 0.22, extraBounce: 0), value: expanded)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.textMuted)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background { ScrollAnchor(active: anchoring) }
            .accessibilityLabel(expanded ? "收起思考过程" : "查看思考过程")
            .accessibilityValue(expanded ? "已展开" : "已收起")

            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    if !thinking.isEmpty {
                        Text(thinking)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textMuted)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(tools) { tool in
                        ToolStepRow(item: tool)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
        }
        .background(Theme.surface, in: shape)
        .clipShape(shape)
        .overlay(shape.stroke(Theme.hairline, lineWidth: 1))
        .onChange(of: expanded) { _, _ in
            DispatchQueue.main.async {
                DispatchQueue.main.async {
                    anchoring = false
                }
            }
        }
    }
}

private struct ScrollAnchor: NSViewRepresentable {
    var active: Bool

    func makeNSView(context: Context) -> ScrollAnchorView {
        ScrollAnchorView()
    }

    func updateNSView(_ view: ScrollAnchorView, context: Context) {
        view.setActive(active)
    }
}

private final class ScrollAnchorView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private var lockedY: CGFloat?
    private var observers: [NSObjectProtocol] = []
    private weak var cachedScroll: ChatNSScrollView?

    func setActive(_ active: Bool) {
        if active {
            if lockedY == nil {
                chatScroll()?.onUserScroll?()
                lockedY = viewportY()
                observe()
            }
            restore()
        } else {
            lockedY = nil
            removeObservers()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        cachedScroll = nil
        if window == nil {
            removeObservers()
        } else if lockedY != nil {
            observe()
            restore()
        }
    }

    override func layout() {
        super.layout()
        guard lockedY != nil else { return }
        restore()
    }

    deinit {
        removeObservers()
    }

    private func observe() {
        removeObservers()
        guard let scroll = chatScroll() else { return }
        let restore: (Notification) -> Void = { [weak self] _ in
            self?.restore()
        }
        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: scroll.documentView,
                queue: .main,
                using: restore
            )
        )
    }

    private func removeObservers() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
    }

    private func restore() {
        guard let lockedY, let scroll = chatScroll(), let y = viewportY(in: scroll) else { return }
        let delta = y - lockedY
        guard abs(delta) > 0.4 else { return }
        let clip = scroll.contentView
        var origin = clip.bounds.origin
        origin.y += delta
        let maxY = max((scroll.documentView?.bounds.height ?? 0) - clip.bounds.height, 0)
        origin.y = min(max(origin.y, 0), maxY)
        clip.setBoundsOrigin(origin)
        scroll.reflectScrolledClipView(clip)
    }

    private func viewportY() -> CGFloat? {
        guard let scroll = chatScroll() else { return nil }
        return viewportY(in: scroll)
    }

    private func viewportY(in scroll: ChatNSScrollView) -> CGFloat? {
        let clip = scroll.contentView
        return convert(bounds, to: clip).minY - clip.bounds.minY
    }

    private func chatScroll() -> ChatNSScrollView? {
        if let cachedScroll { return cachedScroll }
        var view: NSView? = self
        while let current = view {
            if let scroll = current as? ChatNSScrollView {
                cachedScroll = scroll
                return scroll
            }
            view = current.superview
        }
        return nil
    }
}

private struct ToolStepRow: View {
    var item: ToolItem
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var anchoring = false

    private var extraInput: String {
        let input = item.input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return "" }
        let shown = item.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        if input == shown || input == item.name { return "" }
        return input
    }

    private var extraOutput: String {
        item.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var extraText: String {
        [extraInput, extraOutput].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private var canExpand: Bool {
        extraText.contains("\n") || extraText.count > 80
    }

    private var showsExtra: Bool {
        if extraText.isEmpty { return false }
        return canExpand ? expanded : true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                guard canExpand else { return }
                anchoring = true
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    expanded.toggle()
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.textMuted)
                        .opacity(canExpand ? 1 : 0)
                        .frame(width: 10, height: 10)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .animation(reduceMotion ? nil : .snappy(duration: 0.22, extraBounce: 0), value: expanded)
                    Text(item.name)
                        .font(Theme.monoFont)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if !item.detail.isEmpty, item.detail != item.name {
                        Text(item.detail)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(statusLabel)
                        .font(Theme.monoFont)
                        .foregroundStyle(Theme.textMuted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canExpand)
            .background { ScrollAnchor(active: anchoring) }
            .accessibilityLabel(canExpand ? (expanded ? "收起这一步" : "查看完整命令和输出") : item.name)

            if showsExtra {
                VStack(alignment: .leading, spacing: 8) {
                    if !extraInput.isEmpty {
                        Text(extraInput)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.text)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !extraOutput.isEmpty {
                        Text(extraOutput)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.textMuted)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.leading, 18)
            }
        }
        .onChange(of: expanded) { _, _ in
            DispatchQueue.main.async {
                DispatchQueue.main.async {
                    anchoring = false
                }
            }
        }
    }

    private var statusLabel: String {
        switch item.status {
        case "running", "streaming": return "进行中"
        case "error", "failed": return "失败"
        default: return "完成"
        }
    }
}
