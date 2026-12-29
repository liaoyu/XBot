import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XBotCore

private enum ComposerMetrics {
    static let toolbarHeight: CGFloat = 26
    /// Compact chrome used to derive `textMinHeight`, not the on-screen card height.
    static let chatHeight: CGFloat = 60
    static let chatMaxHeight: CGFloat = 240
    static let editHeight: CGFloat = 320
    static let chatCorner: CGFloat = 16
    static let editCorner: CGFloat = 14
    static let lineMinHeight: CGFloat = 22
    static let textMinHeight: CGFloat = max(chatHeight - toolbarHeight, lineMinHeight)
    static let textMaxHeight: CGFloat = max(chatMaxHeight - toolbarHeight, lineMinHeight)
    static let textEditHeight: CGFloat = max(editHeight - toolbarHeight, lineMinHeight)
}

struct ComposerView: View {
    @EnvironmentObject private var store: AppStore
    @State private var dropping = false
    @State private var pasteMonitor: Any?
    @State private var focusToken = 0
    @State private var editing = false
    @State private var chatTextHeight = ComposerMetrics.textMinHeight

    private var canSend: Bool {
        store.connection.isReady
            && !store.hasPendingForm
            && (
                !store.currentChat.composer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || !store.draftAttachments.isEmpty
            )
    }

    private var composerEnabled: Bool {
        store.connection.isReady && !store.hasPendingForm
    }

    private var placeholder: String {
        "给\(store.selectedBot?.name ?? "助手")发消息"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !store.draftAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.draftAttachments) { file in
                            DraftAttachmentChip(file: file) {
                                store.removeAttachment(file.id)
                            }
                        }
                    }
                }
                .padding(.leading, 4)
                .padding(.trailing, 34)
            }

            ComposerTextField(
                text: store.composerBinding,
                placeholder: editing ? "" : placeholder,
                enabled: composerEnabled,
                editing: editing,
                focusToken: focusToken,
                onSubmit: sendMessage,
                onCollapse: { setEditing(false) },
                onToggleEditing: toggleEditing,
                onHistoryStep: { up, text in store.stepPromptHistory(up: up, text: text) },
                onPasteAttachments: { store.pasteClipboardAttachments() },
                onMeasuredHeight: { height in
                    guard abs(chatTextHeight - height) > 0.5 else { return }
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        chatTextHeight = height
                    }
                }
            )
            .padding(.trailing, 34)
            .frame(height: editing ? ComposerMetrics.textEditHeight : chatTextHeight)

            HStack(alignment: .center, spacing: 6) {
                Button {
                    store.pickAttachments()
                } label: {
                    Image(systemName: "paperclip")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(composerEnabled ? Theme.text : Theme.textMuted)
                        .frame(width: 22, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!composerEnabled)
                .tooltip("添加图片或文件")
                .accessibilityLabel("添加图片或文件")

                Spacer(minLength: 8)

                if store.isSending {
                    Button {
                        Task { await store.stop() }
                    } label: {
                        Text("停止")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(Theme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        sendMessage()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(canSend ? Theme.onAccent : Theme.textMuted)
                            .frame(width: 26, height: 26)
                            .background(canSend ? Theme.accent : Theme.faint, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .tooltip(editing ? "发送 (⌘↩)" : "发送")
                    .accessibilityLabel("发送")
                }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(
            Theme.surface,
            in: RoundedRectangle(cornerRadius: editing ? ComposerMetrics.editCorner : ComposerMetrics.chatCorner, style: .continuous)
        )
        .overlay(
            RoundedRectangle(
                cornerRadius: editing ? ComposerMetrics.editCorner : ComposerMetrics.chatCorner,
                style: .continuous
            )
            .stroke(dropping ? Theme.accent : Theme.hairline, lineWidth: dropping ? 1.5 : 1)
        )
        .overlay(alignment: .topTrailing) {
            Button {
                toggleEditing()
            } label: {
                Image(systemName: editing
                    ? "arrow.up.right.and.arrow.down.left"
                    : "arrow.down.left.and.arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(composerEnabled ? Theme.text.opacity(0.72) : Theme.textMuted)
                    .frame(width: 26, height: 26)
                    .background(
                        editing ? Theme.faint : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!composerEnabled)
            .tooltip(editing ? "收起（Esc）" : "展开编辑")
            .accessibilityLabel(editing ? "收起编辑" : "展开编辑")
            .padding(.top, 6)
            .padding(.trailing, 6)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 18)
        .padding(.top, 8)
        .animation(.easeOut(duration: 0.18), value: editing)
        .animation(nil, value: store.currentChat.composer)
        .onAppear {
            focusComposer()
            installPasteMonitor()
        }
        .onDisappear { removePasteMonitor() }
        .onChange(of: store.selectedBotID) { _, _ in
            store.resetPromptRecall()
            setEditing(false)
            focusComposer()
        }
        .onChange(of: store.selectedSessionID) { _, _ in
            store.resetPromptRecall()
            setEditing(false)
            focusComposer()
        }
        .onChange(of: store.connection.isReady) { _, ready in
            if ready { focusComposer() }
        }
        .onChange(of: store.hasPendingForm) { _, pending in
            if !pending { focusComposer() }
        }
        .onDrop(of: Self.dropTypes, isTargeted: $dropping) { providers in
            guard !store.hasPendingForm else { return false }
            Task { await ingest(providers) }
            return true
        }
    }

    private func toggleEditing() {
        setEditing(!editing)
        focusComposer()
    }

    private func setEditing(_ value: Bool) {
        guard editing != value else { return }
        editing = value
    }

    private func sendMessage() {
        guard canSend, !store.isSending else { return }
        setEditing(false)
        Task { await store.send() }
    }

    private func installPasteMonitor() {
        removePasteMonitor()
        pasteMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard NSApp.keyWindow?.firstResponder is ComposerNSTextView,
                  flags.contains(.command),
                  !flags.contains(.shift),
                  !flags.contains(.option),
                  event.charactersIgnoringModifiers?.lowercased() == "v",
                  store.pasteClipboardAttachments() else {
                return event
            }
            return nil
        }
    }

    private func removePasteMonitor() {
        if let pasteMonitor {
            NSEvent.removeMonitor(pasteMonitor)
            self.pasteMonitor = nil
        }
    }

    private static let dropTypes: [UTType] = [.fileURL, .image, .png, .jpeg, .tiff, .gif, .webP]

    private func focusComposer() {
        guard store.connection.isReady, !store.isSending, !store.hasPendingForm else { return }
        focusToken += 1
    }

    private func ingest(_ providers: [NSItemProvider]) async {
        guard !store.hasPendingForm else { return }
        var urls: [URL] = []
        var images: [NSImage] = []
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
               let url = await loadFileURL(provider) {
                urls.append(url)
                continue
            }
            if let image = await loadImage(provider) {
                images.append(image)
            }
        }
        if !urls.isEmpty {
            store.addAttachments(from: urls)
        }
        for image in images {
            store.addPastedImage(image)
        }
    }

    private func loadFileURL(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL?
                if let value = item as? URL {
                    url = value
                } else if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let string = item as? String {
                    url = URL(string: string)
                } else {
                    url = nil
                }
                continuation.resume(returning: url)
            }
        }
    }

    private func loadImage(_ provider: NSItemProvider) async -> NSImage? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data, let image = NSImage(data: data) else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: image)
            }
        }
    }
}

private struct DraftAttachmentChip: View {
    var file: ChatAttachment
    var onRemove: () -> Void
    @EnvironmentObject private var store: AppStore
    @Environment(\.openImagePreview) private var openImagePreview
    @EnvironmentObject private var flights: ImageFlightStore

    var body: some View {
        HStack(spacing: 6) {
            Button {
                previewIfImage()
            } label: {
                HStack(spacing: 6) {
                    AttachmentPreview(file: file, size: 28)
                    Text(file.name)
                        .font(.system(size: 12))
                        .lineLimit(1)
                        .foregroundStyle(Theme.text)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(file.isImage ? "预览" : file.name)
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.textMuted)
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("移除")
        }
        .padding(.leading, 4)
        .padding(.trailing, 8)
        .padding(.vertical, 4)
        .background(Theme.faint, in: Capsule())
    }

    private func previewIfImage() {
        guard file.isImage else { return }
        let images = store.draftAttachments.filter(\.isImage)
        guard let index = images.firstIndex(where: { $0.id == file.id }) else { return }
        openImagePreview(
            ImagePreviewRequest(
                images: images,
                index: index,
                origin: flights.origin(for: file.id)
            )
        )
    }
}

private struct ComposerTextField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var enabled: Bool
    var editing: Bool
    var focusToken: Int
    var onSubmit: () -> Void
    var onCollapse: () -> Void
    var onToggleEditing: () -> Void
    var onHistoryStep: (Bool, String) -> String?
    var onPasteAttachments: () -> Bool
    var onMeasuredHeight: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> ComposerHost {
        let host = ComposerHost()
        let view = host.editor
        view.delegate = context.coordinator
        view.drawsBackground = false
        view.backgroundColor = .clear
        view.isRichText = false
        view.allowsUndo = true
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainerInset = NSSize(width: 0, height: 2)
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.heightTracksTextView = false
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.font = .systemFont(ofSize: 14)
        view.textColor = Theme.NS.text
        view.insertionPointColor = Theme.NS.text
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.enabledTextCheckingTypes = 0
        view.placeholder = placeholder
        view.newlineOnReturn = editing
        bindEditor(view, coordinator: context.coordinator)
        return host
    }

    func updateNSView(_ host: ComposerHost, context: Context) {
        context.coordinator.parent = self
        let view = host.editor
        view.isEditable = enabled
        view.isSelectable = true
        view.placeholder = placeholder
        view.newlineOnReturn = editing
        bindEditor(view, coordinator: context.coordinator)
        if !view.hasMarkedText(), view.string != text {
            let selected = view.selectedRange()
            view.string = text
            let maxLoc = (view.string as NSString).length
            if NSMaxRange(selected) <= maxLoc {
                view.setSelectedRange(selected)
            }
        }
        if context.coordinator.lastFocusToken != focusToken {
            context.coordinator.lastFocusToken = focusToken
            DispatchQueue.main.async {
                view.window?.makeFirstResponder(view)
            }
        }
        if context.coordinator.lastEditing != editing {
            context.coordinator.lastEditing = editing
            context.coordinator.measuredHeights.removeAll()
            host.suppressScroller(for: 0.22)
        }
        host.syncEditorSize()
        Self.reportHeight(host, coordinator: context.coordinator)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ComposerHost, context: Context) -> CGSize? {
        let width = proposal.width ?? nsView.bounds.width
        if editing {
            return CGSize(width: width, height: ComposerMetrics.textEditHeight)
        }
        guard width > 1 else {
            return CGSize(width: width, height: ComposerMetrics.textMinHeight)
        }
        let coordinator = context.coordinator
        let marked = nsView.editor.hasMarkedText()
        let text = nsView.editor.string
        if !marked {
            if coordinator.measuredText != text {
                coordinator.measuredText = text
                coordinator.measuredHeights.removeAll()
            }
            if let height = coordinator.measuredHeights[width] {
                return CGSize(width: width, height: height)
            }
        }
        let height = Self.measure(nsView.editor.attributedString(), width: width)
        if !marked {
            coordinator.measuredHeights[width] = height
        }
        return CGSize(width: width, height: height)
    }

    private static func measure(_ string: NSAttributedString, width: CGFloat) -> CGFloat {
        let storage = NSTextStorage(attributedString: string)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        let used = max(layout.usedRect(for: container).maxY, layout.extraLineFragmentRect.maxY)
        return min(max(ceil(used + 4), ComposerMetrics.textMinHeight), ComposerMetrics.textMaxHeight)
    }

    private static func reportHeight(_ host: ComposerHost, coordinator: Coordinator) {
        let width = max(host.bounds.width, host.contentView.bounds.width, 1)
        let height = measure(host.editor.attributedString(), width: width)
        guard abs(coordinator.lastReportedHeight - height) > 0.5 else { return }
        coordinator.lastReportedHeight = height
        DispatchQueue.main.async {
            coordinator.parent.onMeasuredHeight(height)
        }
    }

    private func bindEditor(_ view: ComposerNSTextView, coordinator: Coordinator) {
        view.onPasteAttachments = { [weak coordinator] in
            coordinator?.parent.onPasteAttachments() ?? false
        }
        view.onSubmit = { [weak coordinator] in
            coordinator?.parent.onSubmit()
        }
        view.onCollapse = { [weak coordinator] in
            coordinator?.parent.onCollapse()
        }
        view.onToggleEditing = { [weak coordinator] in
            coordinator?.parent.onToggleEditing()
        }
        view.onHistoryStep = { [weak coordinator] up, text in
            coordinator?.parent.onHistoryStep(up, text)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerTextField
        var lastFocusToken = 0
        var lastEditing = false
        var lastReportedHeight: CGFloat = 0
        var measuredText = ""
        var measuredHeights: [CGFloat: CGFloat] = [:]

        init(_ parent: ComposerTextField) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, !view.hasMarkedText() else { return }
            measuredText = view.string
            measuredHeights.removeAll()
            parent.text = view.string
            if let host = view.enclosingScrollView as? ComposerHost {
                ComposerTextField.reportHeight(host, coordinator: self)
            }
            view.scrollRangeToVisible(view.selectedRange())
        }
    }
}

private final class ComposerClipView: NSClipView {
    override var isFlipped: Bool { true }
}

private final class ComposerScroller: NSScroller {
    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
        7
    }

    override func draw(_ dirtyRect: NSRect) {
        drawKnob()
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func drawKnob() {
        var knob = rect(for: .knob).insetBy(dx: 2, dy: 3)
        knob.size.width = 3
        Theme.NS.textMuted.withAlphaComponent(0.45).setFill()
        NSBezierPath(roundedRect: knob, xRadius: 1.5, yRadius: 1.5).fill()
    }
}

private final class ComposerHost: NSScrollView {
    let editor = ComposerNSTextView()
    private var scrollerSuppressed = false
    private var scrollerResume: DispatchWorkItem?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        drawsBackground = false
        backgroundColor = .clear
        let scroller = ComposerScroller()
        scroller.controlSize = .mini
        scroller.scrollerStyle = .overlay
        verticalScroller = scroller
        hasVerticalScroller = false
        hasHorizontalScroller = false
        autohidesScrollers = true
        scrollerStyle = .overlay
        verticalScrollElasticity = .none
        horizontalScrollElasticity = .none
        automaticallyAdjustsContentInsets = false
        contentInsets = .init()
        usesPredominantAxisScrolling = true
        borderType = .noBorder
        let clip = ComposerClipView()
        clip.drawsBackground = false
        clip.documentView = editor
        contentView = clip
        documentView = editor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    deinit {
        scrollerResume?.cancel()
    }

    override func setFrameSize(_ newSize: NSSize) {
        if newSize.height < bounds.height {
            applyScroller(overflows: false)
        }
        super.setFrameSize(newSize)
        syncEditorSize()
    }

    override func layout() {
        super.layout()
        syncEditorSize()
    }

    func suppressScroller(for duration: TimeInterval) {
        scrollerSuppressed = true
        applyScroller(overflows: false)
        scrollerResume?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.scrollerSuppressed = false
            self.syncEditorSize()
        }
        scrollerResume = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func syncEditorSize() {
        let width = max(contentView.bounds.width, 1)
        editor.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        guard let layoutManager = editor.layoutManager, let container = editor.textContainer else { return }
        layoutManager.ensureLayout(for: container)
        let inset = editor.textContainerInset.height * 2
        let used = max(layoutManager.usedRect(for: container).height, layoutManager.extraLineFragmentRect.maxY)
        let contentHeight = max(ceil(used + inset), ComposerMetrics.lineMinHeight)
        let clipHeight = contentView.bounds.height
        let cap = editor.newlineOnReturn ? ComposerMetrics.textEditHeight : ComposerMetrics.textMaxHeight
        let overflows = contentHeight > cap + 0.5
        let height: CGFloat
        if scrollerSuppressed {
            height = max(clipHeight, ComposerMetrics.lineMinHeight)
        } else if overflows {
            height = contentHeight
        } else {
            height = min(max(contentHeight, clipHeight), cap)
        }
        let frame = NSRect(x: 0, y: 0, width: width, height: height)
        if editor.frame != frame {
            editor.frame = frame
        }
        if !overflows, contentView.bounds.minY != 0 {
            contentView.scroll(to: NSPoint(x: 0, y: 0))
        }
        applyScroller(overflows: overflows)
    }

    private func applyScroller(overflows: Bool) {
        let show = overflows && !scrollerSuppressed
        if hasVerticalScroller != show {
            hasVerticalScroller = show
        }
        verticalScroller?.alphaValue = show ? 1 : 0
        verticalScrollElasticity = show ? .automatic : .none
    }
}

private final class ComposerNSTextView: NSTextView {
    var onPasteAttachments: (() -> Bool)?
    var onSubmit: (() -> Void)?
    var onCollapse: (() -> Void)?
    var onToggleEditing: (() -> Void)?
    var onHistoryStep: ((Bool, String) -> String?)?
    var newlineOnReturn = false
    var placeholder = "" {
        didSet {
            if placeholder != oldValue { needsDisplay = true }
        }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    override func paste(_ sender: Any?) {
        if onPasteAttachments?() == true { return }
        super.paste(sender)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        if onPasteAttachments?() == true { return }
        super.pasteAsPlainText(sender)
    }

    override func readSelection(from pboard: NSPasteboard) -> Bool {
        if onPasteAttachments?() == true { return true }
        return super.readSelection(from: pboard)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.type == .keyDown else {
            return super.performKeyEquivalent(with: event)
        }
        let flags = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.function, .numericPad, .capsLock])
        if flags.contains(.command),
           !flags.contains(.shift),
           !flags.contains(.option),
           event.charactersIgnoringModifiers?.lowercased() == "v",
           onPasteAttachments?() == true {
            return true
        }
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        if isReturn, flags.contains(.command), !hasMarkedText() {
            if flags.contains(.shift) {
                onToggleEditing?()
            } else {
                onSubmit?()
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        needsDisplay = true
    }

    override func unmarkText() {
        super.unmarkText()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if string.isEmpty, !hasMarkedText(), !placeholder.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 14),
                .foregroundColor: Theme.NS.textMuted,
            ]
            let text = placeholder as NSString
            let size = text.size(withAttributes: attrs)
            var rect = bounds
            rect.origin.y = textContainerInset.height
            rect.size.height = size.height
            text.draw(in: rect, withAttributes: attrs)
        }
        super.draw(dirtyRect)
    }

    override func keyDown(with event: NSEvent) {
        if hasMarkedText() {
            super.keyDown(with: event)
            return
        }

        let flags = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.function, .numericPad, .capsLock])
        let isReturn = event.keyCode == 36 || event.keyCode == 76

        if event.keyCode == 53 {
            if newlineOnReturn {
                onCollapse?()
                return
            }
            super.keyDown(with: event)
            return
        }

        let isUp = event.keyCode == 126
        let isDown = event.keyCode == 125
        if (isUp || isDown), flags.isEmpty, selectedRange().length == 0 {
            if let next = onHistoryStep?(isUp, string) {
                if string != next {
                    string = next
                    let end = (string as NSString).length
                    setSelectedRange(NSRange(location: end, length: 0))
                    delegate?.textDidChange?(Notification(name: NSText.didChangeNotification, object: self))
                    (enclosingScrollView as? ComposerHost)?.syncEditorSize()
                    scrollRangeToVisible(selectedRange())
                }
                return
            }
        }

        if isReturn {
            if flags.contains(.command), flags.contains(.shift) {
                onToggleEditing?()
                return
            }
            if flags.contains(.command) {
                onSubmit?()
                return
            }
            if newlineOnReturn || flags.contains(.shift) || flags.contains(.option) {
                super.insertNewline(nil)
                return
            }
            onSubmit?()
            return
        }

        super.keyDown(with: event)
    }

    override func insertNewline(_ sender: Any?) {
        if hasMarkedText() { return }
        if newlineOnReturn {
            super.insertNewline(sender)
        } else {
            onSubmit?()
        }
    }

    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) {
        if hasMarkedText() { return }
        super.insertNewline(sender)
    }

    override func insertLineBreak(_ sender: Any?) {
        if hasMarkedText() { return }
        super.insertLineBreak(sender)
    }

    override func cancelOperation(_ sender: Any?) {
        if newlineOnReturn {
            onCollapse?()
            return
        }
        super.cancelOperation(sender)
    }

    override func scrollWheel(with event: NSEvent) {
        if let scroll = enclosingScrollView {
            let document = scroll.documentView?.bounds.height ?? 0
            if document > scroll.contentView.bounds.height + 0.5 {
                super.scrollWheel(with: event)
                return
            }
        }
        nextResponder?.scrollWheel(with: event)
    }
}
