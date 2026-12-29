import AppKit
import SwiftUI
import XBotCore

struct AutomationPopover: View {
    @EnvironmentObject private var store: AppStore
    @Binding var showingComposer: Bool
    @Binding var editing: OCAutomation?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                editing = nil
                showingComposer = true
            } label: {
                actionRow(title: "添加定时任务", symbol: "plus")
            }
            .buttonStyle(.plain)
            .disabled(!store.connection.isReady || store.selectedBot == nil)

            if store.isLoadingAutomations && store.currentAutomations.isEmpty {
                Divider().padding(.vertical, 4)
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在加载")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textMuted)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            } else if let error = store.automationError, store.currentAutomations.isEmpty {
                Divider().padding(.vertical, 4)
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            } else if !store.currentAutomations.isEmpty {
                Divider().padding(.vertical, 4)
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(store.currentAutomations) { item in
                            AutomationRow(item: item) {
                                editing = item
                                showingComposer = true
                            }
                        }
                    }
                }
                .frame(maxHeight: 360)
                .smoothDiscreteWheel()
            }

            if let error = store.automationError, !store.currentAutomations.isEmpty {
                Divider().padding(.vertical, 4)
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
            }
        }
        .padding(8)
        .frame(width: 260)
        .themedPopoverSurface()
        .onAppear {
            Task { await store.refreshAutomations() }
        }
    }

    private func actionRow(title: String, symbol: String) -> some View {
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

private struct AutomationRow: View {
    @EnvironmentObject private var store: AppStore
    var item: OCAutomation
    var onEdit: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(AutomationLogic.statusLabel(item))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textMuted)
            }
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textMuted)
                .lineLimit(1)
            HStack(spacing: 12) {
                if item.status == .paused {
                    rowButton("继续") {
                        Task { await store.resumeAutomation(item) }
                    }
                } else if item.status == .active {
                    rowButton("暂停") {
                        Task { await store.pauseAutomation(item) }
                    }
                }
                if item.status != .done {
                    rowButton("现在跑") {
                        Task { await store.runAutomation(item) }
                    }
                    rowButton("编辑", action: onEdit)
                }
                Spacer(minLength: 8)
                if hovering {
                    Button {
                        Task { await store.deleteAutomation(item) }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(red: 0.86, green: 0.52, blue: 0.42))
                    }
                    .buttonStyle(.plain)
                    .help("删除定时任务")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(hovering ? Theme.faint : Color.clear)
        )
        .onHover { hovering = $0 }
    }

    private var subtitle: String {
        var parts = [AutomationLogic.triggerSummary(item.trigger)]
        if let due = AutomationLogic.nextDueLabel(item.nextDueAt) {
            parts.append(due)
        }
        if let outcome = AutomationLogic.outcomeLabel(item.lastOutcome) {
            parts.append(outcome)
        }
        return parts.joined(separator: " · ")
    }

    private func rowButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.text)
        }
        .buttonStyle(.plain)
    }
}

struct AutomationComposer: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var editing: OCAutomation? = nil
    @State private var draft = AutomationDraft()
    @State private var submitting = false
    @State private var showingOncePicker = false
    @State private var everyAmountText = "1"
    @FocusState private var focusedField: Field?

    private var isEditing: Bool { editing != nil }

    private enum Field {
        case cron, every
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(isEditing ? "编辑定时任务" : "添加定时任务")
                .font(Theme.serifFont)
                .foregroundStyle(Theme.text)

            labeled("名称") {
                PromptEditor(text: $draft.name, placeholder: "可选，默认用任务内容", singleLine: true)
                    .padding(10)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            labeled("任务") {
                PromptEditor(text: $draft.prompt, placeholder: "到点后发给这个助手", focusOnAppear: true)
                    .padding(10)
                    .frame(minHeight: 88, alignment: .top)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            labeled("何时") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        ForEach(AutomationSchedule.allCases) { schedule in
                            Button {
                                draft.schedule = schedule
                            } label: {
                                Text(schedule.label)
                                    .font(.system(size: 12, weight: draft.schedule == schedule ? .semibold : .regular))
                                    .foregroundStyle(draft.schedule == schedule ? Theme.onAccent : Theme.text)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        draft.schedule == schedule ? Theme.accent : Theme.faint,
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    scheduleFields
                }
            }

            if store.selectedSessionID != nil {
                Button {
                    draft.bindCurrentSession.toggle()
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: draft.bindCurrentSession ? "checkmark.square.fill" : "square")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(draft.bindCurrentSession ? Theme.accent : Theme.textMuted)
                            .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("固定到当前对话")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.text)
                            Text(bindHint)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textMuted)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if let error = store.automationError {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(red: 0.86, green: 0.52, blue: 0.42))
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.text)
                Button {
                    submit()
                } label: {
                    Text(isEditing ? "保存" : "添加")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(Theme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!AutomationLogic.canSubmit(draft) || submitting)
            }
        }
        .padding(24)
        .frame(width: 480)
        .background(Theme.bg)
        .onAppear {
            if let editing {
                draft = AutomationLogic.draft(from: editing)
                everyAmountText = "\(draft.everyAmount)"
                draft.bindCurrentSession = AutomationLogic.isBound(editing, toSession: store.selectedSessionID ?? "")
            }
        }
    }

    private var bindHint: String {
        if isEditing {
            return draft.bindCurrentSession ? "改绑到正在看的这条" : "保持原来绑定的对话"
        }
        return draft.bindCurrentSession ? "每次运行都发到正在看的这条" : "不勾则单独开一条对话，结果写到那里"
    }

    @ViewBuilder
    private var scheduleFields: some View {
        switch draft.schedule {
        case .once:
            scheduleButton(
                symbol: "calendar",
                title: onceLabel,
                showing: $showingOncePicker
            ) {
                DatePicker(
                    "时间",
                    selection: $draft.at,
                    in: Date()...,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(8)
                .frame(width: 280)
            }
        case .daily, .weekdays:
            HStack(spacing: 8) {
                Image(systemName: "clock")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
                    .frame(width: 16)
                DatePicker(
                    "时间",
                    selection: clockBinding,
                    displayedComponents: [.hourAndMinute]
                )
                .datePickerStyle(.compact)
                .labelsHidden()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .every:
            HStack(spacing: 8) {
                Image(systemName: "repeat")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
                    .frame(width: 16)
                Button {
                    setEveryAmount(draft.everyAmount - 1)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 22, height: 22)
                        .background(Theme.faint, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(draft.everyAmount <= 1)
                TextField("", text: everyAmountBinding)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .focused($focusedField, equals: .every)
                    .frame(width: 36)
                    .onSubmit { normalizeEveryAmount() }
                Button {
                    setEveryAmount(draft.everyAmount + 1)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 22, height: 22)
                        .background(Theme.faint, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(draft.everyAmount >= 999)
                HStack(spacing: 4) {
                    ForEach(AutomationEveryUnit.allCases) { unit in
                        Button {
                            draft.everyUnit = unit
                        } label: {
                            Text(unit.label)
                                .font(.system(size: 12, weight: draft.everyUnit == unit ? .semibold : .regular))
                                .foregroundStyle(draft.everyUnit == unit ? Theme.onAccent : Theme.text)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    draft.everyUnit == unit ? Theme.accent : Color.clear,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onChange(of: focusedField) { _, field in
                if field != .every {
                    normalizeEveryAmount()
                }
            }
        case .cron:
            TextField(
                "",
                text: $draft.cron,
                prompt: Text("分 时 日 月 周").foregroundStyle(Theme.textMuted)
            )
            .textFieldStyle(.plain)
            .font(Theme.monoFont)
            .foregroundStyle(Theme.text)
            .focused($focusedField, equals: .cron)
            .padding(10)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var onceLabel: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: draft.at)
    }

    private var everyAmountBinding: Binding<String> {
        Binding(
            get: { everyAmountText },
            set: { raw in
                let digits = raw.filter(\.isNumber)
                everyAmountText = String(digits.prefix(3))
                if let value = Int(everyAmountText) {
                    draft.everyAmount = min(max(value, 1), 999)
                }
            }
        )
    }

    private func setEveryAmount(_ value: Int) {
        let next = min(max(value, 1), 999)
        draft.everyAmount = next
        everyAmountText = "\(next)"
    }

    private func normalizeEveryAmount() {
        if Int(everyAmountText) == nil {
            setEveryAmount(draft.everyAmount)
        } else {
            everyAmountText = "\(draft.everyAmount)"
        }
    }

    private var clockBinding: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(from: DateComponents(hour: draft.hour, minute: draft.minute)) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                draft.hour = parts.hour ?? 9
                draft.minute = parts.minute ?? 0
            }
        )
    }

    private func labeled(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textMuted)
            content()
        }
    }

    private func scheduleButton<Popover: View>(
        symbol: String,
        title: String,
        showing: Binding<Bool>,
        @ViewBuilder popover: @escaping () -> Popover
    ) -> some View {
        Button {
            showing.wrappedValue.toggle()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .popover(isPresented: showing, arrowEdge: .bottom) {
            popover()
                .themedPopoverSurface()
        }
    }

    private func submit() {
        submitting = true
        Task {
            if let editing {
                await store.updateAutomation(editing, draft: draft)
            } else {
                await store.createAutomation(draft)
            }
            submitting = false
            if store.automationError == nil {
                dismiss()
            }
        }
    }
}

private struct PromptEditor: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var focusOnAppear = false
    var singleLine = false

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> PromptHost {
        let host = PromptHost()
        let editor = host.editor
        editor.delegate = context.coordinator
        editor.placeholder = placeholder
        editor.singleLine = singleLine
        host.applyLineMode()
        context.coordinator.didFocus = false
        return host
    }

    func updateNSView(_ host: PromptHost, context: Context) {
        context.coordinator.parent = self
        let editor = host.editor
        editor.placeholder = placeholder
        editor.singleLine = singleLine
        host.applyLineMode()
        if !editor.hasMarkedText(), editor.string != text {
            let selected = editor.selectedRange()
            editor.string = text
            let maxLoc = (editor.string as NSString).length
            if NSMaxRange(selected) <= maxLoc {
                editor.setSelectedRange(selected)
            }
        }
        host.syncEditorSize()
        if focusOnAppear, !context.coordinator.didFocus {
            context.coordinator.didFocus = true
            DispatchQueue.main.async {
                editor.window?.makeFirstResponder(editor)
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PromptHost, context: Context) -> CGSize? {
        let width = proposal.width ?? nsView.bounds.width
        if singleLine {
            return CGSize(width: width, height: PromptHost.lineHeight)
        }
        return CGSize(width: width, height: max(proposal.height ?? 68, 68))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PromptEditor
        var didFocus = false

        init(_ parent: PromptEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, !view.hasMarkedText() else { return }
            parent.text = view.string
            if let host = view.enclosingScrollView as? PromptHost {
                host.syncEditorSize()
            }
        }
    }
}

private final class PromptHost: NSScrollView {
    let editor = PromptNSTextView()
    static var lineHeight: CGFloat {
        ceil(NSFont.systemFont(ofSize: NSFont.systemFontSize).boundingRectForFont.height)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        drawsBackground = false
        backgroundColor = .clear
        borderType = .noBorder
        hasVerticalScroller = false
        hasHorizontalScroller = false
        autohidesScrollers = true
        verticalScrollElasticity = .none
        horizontalScrollElasticity = .none
        automaticallyAdjustsContentInsets = false
        contentInsets = .init()
        let clip = PromptClipView()
        clip.drawsBackground = false
        clip.documentView = editor
        contentView = clip
        documentView = editor
        editor.drawsBackground = false
        editor.backgroundColor = .clear
        editor.isRichText = false
        editor.allowsUndo = true
        editor.isHorizontallyResizable = false
        editor.isVerticallyResizable = true
        editor.textContainerInset = .zero
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainer?.widthTracksTextView = true
        editor.font = .systemFont(ofSize: NSFont.systemFontSize)
        editor.textColor = Theme.NS.text
        editor.insertionPointColor = Theme.NS.text
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.enabledTextCheckingTypes = 0
        editor.minSize = .zero
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.autoresizingMask = [.width]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        syncEditorSize()
    }

    override func layout() {
        super.layout()
        syncEditorSize()
    }

    func applyLineMode() {
        editor.textContainer?.maximumNumberOfLines = editor.singleLine ? 1 : 0
        editor.textContainer?.lineBreakMode = editor.singleLine ? .byTruncatingTail : .byWordWrapping
        editor.textContainer?.heightTracksTextView = editor.singleLine
        editor.isVerticallyResizable = !editor.singleLine
    }

    func syncEditorSize() {
        let width = max(contentView.bounds.width, 0)
        editor.textContainer?.containerSize = NSSize(
            width: width,
            height: editor.singleLine ? contentView.bounds.height : CGFloat.greatestFiniteMagnitude
        )
        var frame = editor.frame
        frame.origin = .zero
        frame.size.width = width
        if editor.singleLine {
            frame.size.height = max(contentView.bounds.height, Self.lineHeight)
        } else {
            editor.sizeToFit()
            frame.size.height = max(editor.frame.height, contentView.bounds.height)
        }
        editor.frame = frame
    }
}

private final class PromptClipView: NSClipView {
    override var isFlipped: Bool { true }
}

private final class PromptNSTextView: NSTextView {
    var placeholder = "" {
        didSet {
            if placeholder != oldValue { needsDisplay = true }
        }
    }
    var singleLine = false

    override func insertNewline(_ sender: Any?) {
        if singleLine { return }
        super.insertNewline(sender)
    }

    override func insertTab(_ sender: Any?) {
        window?.selectNextKeyView(sender)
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
                .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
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
}
