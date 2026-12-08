import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XBotCore

struct ComposerView: View {
    @EnvironmentObject private var store: AppStore
    @State private var dropping = false
    @State private var pasteMonitor: Any?
    @State private var focusToken = 0

    private var canSend: Bool {
        store.connection.isReady
            && !store.hasPendingForm
            && (
                !store.currentChat.composer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || !store.draftAttachments.isEmpty
            )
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
                .padding(.horizontal, 4)
            }

            HStack(alignment: .center, spacing: 8) {
                Button {
                    store.pickAttachments()
                } label: {
                    Image(systemName: "paperclip")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(store.connection.isReady ? Theme.text : Theme.textMuted)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!store.connection.isReady || store.hasPendingForm)
                .tooltip("添加图片或文件")
                .accessibilityLabel("添加图片或文件")

                ComposerTextField(
                    text: store.composerBinding,
                    placeholder: "给\(store.selectedBot?.name ?? "助手")发消息",
                    enabled: store.connection.isReady && !store.hasPendingForm,
                    focusToken: focusToken,
                    onSubmit: { Task { await store.send() } },
                    onPasteAttachments: { store.pasteClipboardAttachments() }
                )
                .frame(minHeight: 22)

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
                        Task { await store.send() }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(canSend ? Theme.onAccent : Theme.textMuted)
                            .frame(width: 26, height: 26)
                            .background(canSend ? Theme.accent : Theme.faint, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .tooltip("发送")
                    .accessibilityLabel("发送")
                }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 7)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(dropping ? Theme.accent : Theme.hairline, lineWidth: dropping ? 1.5 : 1)
        )
        .padding(.horizontal, 28)
        .padding(.bottom, 18)
        .padding(.top, 8)
        .onAppear {
            focusComposer()
            installPasteMonitor()
        }
        .onDisappear { removePasteMonitor() }
        .onChange(of: store.selectedBotID) { _, _ in
            focusComposer()
        }
        .onChange(of: store.selectedSessionID) { _, _ in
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
    var focusToken: Int
    var onSubmit: () -> Void
    var onPasteAttachments: () -> Bool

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
        view.onPasteAttachments = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onPasteAttachments() ?? false
        }
        view.onSubmit = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSubmit()
        }
        return host
    }

    func updateNSView(_ host: ComposerHost, context: Context) {
        context.coordinator.parent = self
        let view = host.editor
        view.isEditable = enabled
        view.isSelectable = true
        view.placeholder = placeholder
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
        host.syncEditorSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ComposerHost, context: Context) -> CGSize? {
        let width = proposal.width ?? nsView.bounds.width
        guard width > 1 else {
            return CGSize(width: width, height: 22)
        }
        // Measuring off-view: resizing the live text container on every probe forces a relayout and redraw.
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
        return min(max(ceil(used + 4), 22), 110)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerTextField
        var lastFocusToken = 0
        var measuredText = ""
        var measuredHeights: [CGFloat: CGFloat] = [:]

        init(_ parent: ComposerTextField) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, !view.hasMarkedText() else { return }
            parent.text = view.string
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

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        drawsBackground = false
        backgroundColor = .clear
        let scroller = ComposerScroller()
        scroller.controlSize = .mini
        scroller.scrollerStyle = .overlay
        verticalScroller = scroller
        hasVerticalScroller = true
        hasHorizontalScroller = false
        autohidesScrollers = true
        scrollerStyle = .overlay
        verticalScrollElasticity = .automatic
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

    override func layout() {
        super.layout()
        syncEditorSize()
    }

    func syncEditorSize() {
        let width = max(contentView.bounds.width, 1)
        editor.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        guard let layoutManager = editor.layoutManager, let container = editor.textContainer else { return }
        layoutManager.ensureLayout(for: container)
        let inset = editor.textContainerInset.height * 2
        let used = max(layoutManager.usedRect(for: container).height, layoutManager.extraLineFragmentRect.maxY)
        let height = max(ceil(used + inset), 22, contentView.bounds.height)
        let frame = NSRect(x: 0, y: 0, width: width, height: height)
        if editor.frame != frame {
            editor.frame = frame
        }
    }
}

private final class ComposerNSTextView: NSTextView {
    var onPasteAttachments: (() -> Bool)?
    var onSubmit: (() -> Void)?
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
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if window?.firstResponder === self,
           event.type == .keyDown,
           flags.contains(.command),
           !flags.contains(.shift),
           !flags.contains(.option),
           event.charactersIgnoringModifiers?.lowercased() == "v",
           onPasteAttachments?() == true {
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
            rect.origin.y = max((bounds.height - size.height) / 2, 0)
            rect.size.height = size.height
            text.draw(in: rect, withAttributes: attrs)
        }
        super.draw(dirtyRect)
    }

    override func insertNewline(_ sender: Any?) {
        if hasMarkedText() { return }
        onSubmit?()
    }

    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) {
        if hasMarkedText() { return }
        onSubmit?()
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
