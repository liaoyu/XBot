import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct BotEditorView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var bot: Bot
    @State private var isNew: Bool
    @State private var files: [KnowledgeFile] = []
    @State private var selectedID: String?
    @State private var draftName = ""
    @State private var draftText = ""
    @State private var agentsText = ""
    @State private var showingInstructions = false
    @State private var confirmDelete = false

    private let symbols = [
        "sparkles", "leaf", "moon", "bolt", "book",
        "ant", "star", "globe", "hammer", "heart"
    ]

    init(bot: Bot, isNew: Bool) {
        _bot = State(initialValue: bot)
        _isNew = State(initialValue: isNew)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "新建助手" : "编辑助手")
                .font(Theme.serifFont)
                .foregroundStyle(Theme.text)

            TextField("名称", text: $bot.name)
                .textFieldStyle(.plain)
                .font(Theme.bodyFont)
                .foregroundStyle(Theme.text)
                .padding(10)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack(spacing: 8) {
                ForEach(symbols, id: \.self) { symbol in
                    Button {
                        bot.symbol = symbol
                    } label: {
                        Image(systemName: symbol)
                            .frame(width: 28, height: 28)
                            .foregroundStyle(bot.symbol == symbol ? Theme.onAccent : Theme.textMuted)
                            .background(bot.symbol == symbol ? Theme.accent : Theme.faint, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                ForEach(BotTint.allCases) { tint in
                    Button {
                        bot.tint = tint
                    } label: {
                        Circle()
                            .fill(tint.color)
                            .frame(width: 14, height: 14)
                            .overlay {
                                if bot.tint == tint {
                                    Circle().stroke(Theme.text, lineWidth: 1.5)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .help(tint.label)
                }
            }

            instructions
            knowledge

            HStack {
                if !isNew {
                    Button("删除助手") { confirmDelete = true }
                        .foregroundStyle(Color(red: 0.86, green: 0.52, blue: 0.42))
                        .buttonStyle(.plain)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.textMuted)
                Button("保存") {
                    persistDraft()
                    store.saveBot(bot, agents: agentsText)
                    dismiss()
                }
                .disabled(bot.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .buttonStyle(.plain)
                .foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(Theme.accent, in: Capsule())
            }
        }
        .padding(24)
        .frame(width: 560, height: 620)
        .background(Theme.bg)
        .onAppear {
            agentsText = BotStore.loadAgents(bot)
            reloadFiles(selectFirst: true)
        }
        .onChange(of: bot.name) { oldName, newName in
            if agentsText == BotStore.defaultAgents(name: oldName) {
                agentsText = BotStore.defaultAgents(name: newName)
            }
        }
        .confirmationDialog("删除「\(bot.name)」及其知识库？", isPresented: $confirmDelete) {
            Button("删除", role: .destructive) {
                store.deleteBot(bot)
                dismiss()
            }
        }
    }

    private var selectedFile: KnowledgeFile? {
        files.first { $0.id == selectedID }
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    showingInstructions.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(showingInstructions ? 90 : 0))
                    Text("指令")
                        .font(Theme.navFont)
                }
                .foregroundStyle(Theme.textMuted)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("指令")
            .accessibilityValue(showingInstructions ? "已展开" : "已折叠")

            if showingInstructions {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $agentsText)
                        .font(Theme.bodyFont)
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.automatic)
                        .foregroundStyle(Theme.text)
                        .padding(4)
                        .background(AutohidingScrollers())

                    if agentsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("告诉助手它是谁、该怎么回答")
                            .font(Theme.bodyFont)
                            .foregroundStyle(Theme.textMuted)
                            .padding(.leading, 9)
                            .padding(.top, 4)
                            .allowsHitTesting(false)
                    }
                }
                .smoothDiscreteWheel()
                .padding(8)
                .frame(maxWidth: .infinity)
                .frame(height: 118)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private var knowledge: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("知识库")
                    .font(Theme.navFont)
                    .foregroundStyle(Theme.textMuted)
                Spacer()
                Button("新建") { createNote() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.text)
                Button("加入文件") { pickFiles() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.text)
            }

            if !files.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(files) { file in
                            fileChip(file)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                if selectedFile != nil {
                    HStack(spacing: 8) {
                        TextField("文件名", text: $draftName)
                            .textFieldStyle(.plain)
                            .font(Theme.monoFont)
                            .foregroundStyle(Theme.text)
                        Button {
                            deleteSelected()
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.textMuted)
                        }
                        .buttonStyle(.plain)
                        .help("删除这份资料")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Theme.faint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                ZStack(alignment: .topLeading) {
                    TextEditor(text: $draftText)
                        .font(Theme.bodyFont)
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.automatic)
                        .foregroundStyle(Theme.text)
                        .padding(4)
                        .background(AutohidingScrollers())

                    if draftText.isEmpty {
                        Text(files.isEmpty ? "直接写资料，或拖入 .md / .txt" : "这份资料还是空的")
                            .font(Theme.bodyFont)
                            .foregroundStyle(Theme.textMuted)
                            // TextEditor's 4pt padding plus NSTextView's 5pt lineFragmentPadding.
                            .padding(.leading, 9)
                            .padding(.top, 4)
                            .allowsHitTesting(false)
                    }
                }
                .smoothDiscreteWheel()
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onDrop(of: [.fileURL], isTargeted: nil, perform: handleDrop)
        }
    }

    private func fileChip(_ file: KnowledgeFile) -> some View {
        let selected = file.id == selectedID
        return Button {
            select(file)
        } label: {
            Text(file.name)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Theme.onAccent : Theme.text)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(selected ? Theme.accent : Theme.faint, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func reloadFiles(selectFirst: Bool, prefer name: String? = nil) {
        files = BotStore.knowledgeFiles(bot)
        if let name, let match = files.first(where: { $0.name == name }) {
            select(match, persistCurrent: false)
        } else if let selectedID, let match = files.first(where: { $0.id == selectedID }) {
            select(match, persistCurrent: false)
        } else if selectFirst, let first = files.first {
            select(first, persistCurrent: false)
        } else if files.isEmpty {
            selectedID = nil
            draftName = ""
            draftText = ""
        }
    }

    private func select(_ file: KnowledgeFile, persistCurrent: Bool = true) {
        if persistCurrent {
            persistDraft()
            files = BotStore.knowledgeFiles(bot)
        }
        selectedID = file.id
        draftName = file.name
        draftText = BotStore.loadKnowledge(file)
    }

    private func persistDraft() {
        let text = draftText
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let current = selectedFile {
            BotStore.saveKnowledge(current, text: text)
            if !name.isEmpty, name != current.name {
                let renamed = BotStore.renameKnowledge(current, to: name, in: bot)
                selectedID = renamed.id
                draftName = renamed.name
                files = BotStore.knowledgeFiles(bot)
            }
            return
        }
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let created = BotStore.createKnowledge(named: name.isEmpty ? "memory.md" : name, in: bot, text: text)
            selectedID = created.id
            draftName = created.name
            files = BotStore.knowledgeFiles(bot)
        }
    }

    private func createNote() {
        persistDraft()
        let created = BotStore.createKnowledge(named: "memory.md", in: bot)
        files = BotStore.knowledgeFiles(bot)
        select(created, persistCurrent: false)
    }

    private func deleteSelected() {
        guard let current = selectedFile else { return }
        BotStore.removeKnowledge(current)
        selectedID = nil
        draftName = ""
        draftText = ""
        reloadFiles(selectFirst: true)
    }

    private func pickFiles() {
        persistDraft()
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.plainText, .text, UTType(filenameExtension: "md")].compactMap { $0 }
        if panel.runModal() == .OK {
            BotStore.importKnowledge(urls: panel.urls, into: bot)
            reloadFiles(selectFirst: true, prefer: panel.urls.last?.lastPathComponent)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        persistDraft()
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async {
                    BotStore.importKnowledge(urls: [url], into: bot)
                    reloadFiles(selectFirst: true, prefer: url.lastPathComponent)
                }
            }
        }
        return true
    }
}

/// SwiftUI `TextEditor` keeps a legacy scroller gutter even when the text fits.
private struct AutohidingScrollers: NSViewRepresentable {
    func makeNSView(context: Context) -> AutohidingScrollersView {
        AutohidingScrollersView()
    }

    func updateNSView(_ nsView: AutohidingScrollersView, context: Context) {
        nsView.apply()
    }
}

private final class AutohidingScrollersView: NSView {
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        apply()
    }

    override func layout() {
        super.layout()
        apply()
    }

    func apply() {
        guard let scroll = nearestScrollView() else { return }
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.verticalScrollElasticity = .automatic
    }

    private func nearestScrollView() -> NSScrollView? {
        guard let root = window?.contentView else { return nil }
        let probe = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)
        var best: NSScrollView?
        var bestArea = CGFloat.greatestFiniteMagnitude
        collect(from: root, probe: probe, best: &best, bestArea: &bestArea)
        return best
    }

    private func collect(
        from view: NSView,
        probe: NSPoint,
        best: inout NSScrollView?,
        bestArea: inout CGFloat
    ) {
        if let scroll = view as? NSScrollView {
            let frame = scroll.convert(scroll.bounds, to: nil)
            if frame.contains(probe) {
                let area = frame.width * frame.height
                if area < bestArea {
                    bestArea = area
                    best = scroll
                }
            }
        }
        for child in view.subviews {
            collect(from: child, probe: probe, best: &best, bestArea: &bestArea)
        }
    }
}
