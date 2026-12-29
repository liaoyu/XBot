import AppKit
import SwiftUI
import XBotCore

struct ContentView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var flights = ImageFlightStore()
    @Environment(\.openWindow) private var openWindow
    @State private var showingSessions = false
    @State private var showingAutomations = false
    @State private var showingAutomationComposer = false
    @State private var editingAutomation: OCAutomation?
    @State private var confirmClearSessions = false
    @State private var imagePreview: ImagePreviewRequest?

    var body: some View {
        HStack(spacing: 0) {
            BotPicker()
            VStack(spacing: 0) {
                header
                main
                    .overlay(alignment: .bottom) {
                        if let form = store.pendingForm {
                            questionOverlay(form)
                        }
                    }
                    .animation(.easeOut(duration: 0.18), value: store.pendingForm?.id)
                ComposerView()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg)
        }
        .overlay(alignment: .leading) {
            SidebarResizeHandle(width: store.railWidth) { proposed in
                store.setRailWidth(proposed)
            }
            .offset(x: store.railWidth - 4)
        }
        .animation(nil, value: store.railWidth)
        .frame(minWidth: 920, minHeight: 560)
        .ignoresSafeArea(.container, edges: .top)
        .background(WindowConfigurator())
        .overlay(alignment: .top) {
            if let notice = store.noticeMessage {
                Text(notice)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.hairline))
                    .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
                    .padding(.top, 64)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeOut(duration: 0.18), value: store.noticeMessage)
        .overlay {
            if let preview = imagePreview {
                ImageLightbox(
                    images: preview.images,
                    index: Binding(
                        get: { imagePreview?.index ?? preview.index },
                        set: { imagePreview?.index = $0 }
                    ),
                    origin: preview.origin,
                    onDismissed: {
                        flights.previewingID = nil
                        imagePreview = nil
                    }
                )
            }
        }
        .environmentObject(flights)
        .environment(\.openImagePreview) { request in
            var next = request
            if next.origin == nil, next.images.indices.contains(next.index) {
                next.origin = flights.origin(for: next.images[next.index].id)
            }
            imagePreview = next
        }
        .sheet(item: $store.editorBot) { bot in
            BotEditorView(bot: bot, isNew: !store.bots.contains { $0.id == bot.id })
                .environmentObject(store)
                .onDisappear { store.discardUnsaved(bot) }
        }
        .confirmationDialog("清空全部对话？", isPresented: $confirmClearSessions) {
            Button("清空", role: .destructive) {
                showingSessions = false
                Task { await store.clearConversations() }
            }
        }
        .sheet(isPresented: $showingAutomationComposer, onDismiss: {
            editingAutomation = nil
        }) {
            AutomationComposer(editing: editingAutomation)
                .environmentObject(store)
        }
        .onReceive(NotificationCenter.default.publisher(for: .xbotReopenMainWindow)) { _ in
            openWindow(id: "main")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(store.selectedBot?.name ?? "XBot")
                .font(.system(.title3, design: .serif))
                .foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            headerIconButton("square.and.pencil", help: "新对话") {
                Task { await store.requestNewConversation() }
            }
            .disabled(!store.connection.isReady || store.selectedBot == nil)
            sessionMenu
            automationMenu
            headerIconButton("slider.horizontal.3", help: "编辑助手") {
                store.editorBot = store.selectedBot
            }
            .disabled(store.selectedBot == nil)
        }
        .padding(.leading, 28)
        .padding(.trailing, 16)
        .frame(height: 52)
        .background(WindowDragArea())
    }

    @ViewBuilder
    private var main: some View {
        switch store.connection {
        case .idle, .connecting:
            StatusPane(title: "正在接通", subtitle: "寻找本机 OpenCode")
        case .missingOpenCode:
            StatusPane(
                title: "未找到 OpenCode",
                subtitle: "XBot 只做壳，请先安装本机 CLI",
                retryTitle: "重试"
            ) {
                Task { await store.connect() }
            }
        case .failed(let message):
            StatusPane(title: "无法连接", subtitle: message, retryTitle: "重试") {
                Task { await store.connect() }
            }
        case .ready:
            ChatView()
        }
    }

    private func questionOverlay(_ form: OCForm) -> some View {
        ZStack(alignment: .bottom) {
            Theme.bg.opacity(0.72)
                .contentShape(Rectangle())
            QuestionCard(
                form: form,
                onSubmit: { draft in
                    await store.submitForm(form, draft: draft)
                },
                onDismiss: {
                    Task { await store.dismissForm(form) }
                }
            )
            .padding(.horizontal, 28)
            .padding(.bottom, 8)
        }
        .transition(.opacity)
    }

    private func headerIconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.text.opacity(0.72))
                .frame(width: 30, height: 30)
                .background(Theme.faint, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .tooltip(help)
        .accessibilityLabel(help)
    }

    private var automationMenu: some View {
        headerIconButton("alarm", help: "定时任务") {
            showingAutomations.toggle()
        }
        .disabled(!store.connection.isReady || store.selectedBot == nil)
        .overlay(alignment: .topTrailing) {
            if store.activeAutomationCount > 0 {
                Text(store.activeAutomationCount > 9 ? "9+" : "\(store.activeAutomationCount)")
                    .font(.system(size: store.activeAutomationCount > 9 ? 7 : 8, weight: .bold).monospacedDigit())
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: store.activeAutomationCount > 9 ? 16 : 12, height: 12)
                    .background(Theme.accent, in: Capsule())
                    .offset(x: 2, y: -2)
                    .allowsHitTesting(false)
            }
        }
        .popover(isPresented: $showingAutomations, arrowEdge: .bottom) {
            AutomationPopover(
                showingComposer: $showingAutomationComposer,
                editing: $editingAutomation
            )
                .environmentObject(store)
        }
        .onChange(of: showingAutomationComposer) { _, showing in
            if showing { showingAutomations = false }
        }
    }

    private var sessionMenu: some View {
        headerIconButton("clock", help: "对话历史") {
            showingSessions.toggle()
        }
        .disabled(!store.connection.isReady || store.selectedBot == nil)
        .popover(isPresented: $showingSessions, arrowEdge: .bottom) {
            sessionPopover
        }
    }

    private var sessionPopover: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                showingSessions = false
                Task { await store.requestNewConversation() }
            } label: {
                sessionActionRow(title: "新对话", symbol: "plus")
            }
            .buttonStyle(.plain)
            if !store.sessions.isEmpty {
                Divider().padding(.vertical, 4)
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(store.sessions) { session in
                            SessionHistoryRow(
                                title: ChatLogic.displayTitle(for: session),
                                selected: session.id == store.selectedSessionID,
                                hasAutomation: store.automationSessionIDs.contains(session.id)
                            ) {
                                store.selectSession(session)
                                showingSessions = false
                            } onDelete: {
                                Task { await store.deleteConversation(session) }
                            }
                        }
                    }
                }
                .frame(maxHeight: 320)
                .smoothDiscreteWheel()
                Divider().padding(.vertical, 4)
                Button {
                    confirmClearSessions = true
                } label: {
                    sessionActionRow(title: "清空全部", symbol: "trash")
                        .foregroundStyle(Color(red: 0.86, green: 0.52, blue: 0.42))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .frame(width: 260)
        .themedPopoverSurface()
    }

    private func sessionActionRow(title: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 14)
            Text(title)
                .font(.system(size: 13, weight: .regular))
                .lineLimit(1)
            Spacer(minLength: 8)
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

private struct SessionHistoryRow: View {
    var title: String
    var selected: Bool
    var hasAutomation = false
    var onSelect: () -> Void
    var onDelete: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onSelect) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .lineLimit(1)
                        .foregroundStyle(Theme.text)
                    if hasAutomation {
                        Image(systemName: "alarm")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.textMuted)
                            .layoutPriority(1)
                            .help("这条对话绑了定时任务")
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            ZStack {
                if hovering {
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(red: 0.86, green: 0.52, blue: 0.42))
                    }
                    .buttonStyle(.plain)
                    .help("删除对话")
                } else if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.text)
                }
            }
            .frame(width: 18, height: 18)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected || hovering ? Theme.faint : Color.clear)
        )
        .onHover { hovering = $0 }
    }
}

struct StatusPane: View {
    var title: String
    var subtitle: String
    var retryTitle: String? = nil
    var showsProgress: Bool = false
    var onRetry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            if showsProgress {
                ProgressView()
                    .controlSize(.small)
            }
            if !title.isEmpty {
                Text(title)
                    .font(.system(.title2, design: .serif))
                    .foregroundStyle(Theme.text)
            }
            Text(subtitle)
                .font(.system(.body))
                .foregroundStyle(Theme.textMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            if let retryTitle, let onRetry {
                Button(retryTitle, action: onRetry)
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(Theme.accent, in: Capsule())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { apply(view) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        apply(nsView)
    }

    private func apply(_ view: NSView) {
        guard let window = view.window else { return }
        window.title = "XBot"
        window.identifier = NSUserInterfaceItemIdentifier("main")
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.toolbar = nil
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.backgroundColor = Theme.NS.bg
        window.isMovableByWindowBackground = false
    }
}

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragNSView {
        WindowDragNSView()
    }

    func updateNSView(_ nsView: WindowDragNSView, context: Context) {}
}

final class WindowDragNSView: NSView {
    private var clickMonitor: Any?

    override var mouseDownCanMoveWindow: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeMonitor()
        guard window != nil else { return }
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            self?.handleDoubleClick(event)
            return event
        }
    }

    deinit {
        removeMonitor()
    }

    private func removeMonitor() {
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
            self.clickMonitor = nil
        }
    }

    private func handleDoubleClick(_ event: NSEvent) {
        guard event.clickCount == 2,
              let window,
              event.window === window else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point), !isInteractiveHit(at: event.locationInWindow, in: window) else {
            return
        }
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Minimize":
            window.miniaturize(nil)
        case "None":
            break
        default:
            window.performZoom(nil)
        }
    }

    private func isInteractiveHit(at windowPoint: NSPoint, in window: NSWindow) -> Bool {
        guard let hit = window.contentView?.hitTest(windowPoint) else { return false }
        var current: NSView? = hit
        while let view = current {
            if view is NSControl || view is NSTextView { return true }
            let name = NSStringFromClass(type(of: view))
            if name.localizedCaseInsensitiveContains("button")
                || name.localizedCaseInsensitiveContains("textfield") {
                return true
            }
            current = view.superview
        }
        return false
    }
}

private struct SidebarResizeHandle: View {
    var width: CGFloat
    var onDrag: (CGFloat) -> Void

    var body: some View {
        SidebarResizeNSView(width: width, onDrag: onDrag)
            .frame(width: 8)
            .help("调节侧边栏宽度")
    }
}

private struct SidebarResizeNSView: NSViewRepresentable {
    var width: CGFloat
    var onDrag: (CGFloat) -> Void

    func makeNSView(context: Context) -> ResizeHandleView {
        let view = ResizeHandleView()
        view.width = width
        view.onDrag = onDrag
        return view
    }

    func updateNSView(_ nsView: ResizeHandleView, context: Context) {
        nsView.width = width
        nsView.onDrag = onDrag
    }
}

private final class ResizeHandleView: NSView {
    var width: CGFloat = Theme.railWidth
    var onDrag: ((CGFloat) -> Void)?

    private var dragStartWidth: CGFloat = 0
    private var dragStartX: CGFloat = 0
    private var dragging = false
    private var hovering = false

    override var mouseDownCanMoveWindow: Bool { false }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.invalidateCursorRects(for: self)
        updateTrackingAreas()
    }

    override func layout() {
        super.layout()
        window?.invalidateCursorRects(for: self)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.resizeLeftRight.set()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        NSCursor.resizeLeftRight.set()
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        if !dragging {
            NSCursor.arrow.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        dragging = true
        dragStartWidth = width
        dragStartX = event.locationInWindow.x
        NSCursor.resizeLeftRight.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragging else { return }
        NSCursor.resizeLeftRight.set()
        onDrag?(dragStartWidth + event.locationInWindow.x - dragStartX)
    }

    override func mouseUp(with event: NSEvent) {
        if dragging {
            onDrag?(dragStartWidth + event.locationInWindow.x - dragStartX)
        }
        dragging = false
        if hovering {
            NSCursor.resizeLeftRight.set()
        } else {
            NSCursor.arrow.set()
        }
    }
}
