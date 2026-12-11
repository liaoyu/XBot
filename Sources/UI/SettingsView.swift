import AppKit
import SwiftUI
import XBotCore

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var highlightedID: String?
    @State private var hoveredID: String?
    @State private var isLoading = false
    @State private var pendingModel: OCModel?
    @State private var hasPending = false
    @State private var keyMonitor: Any?
    @State private var hostWindow: NSWindow?
    @FocusState private var searchFocused: Bool

    private static let defaultID = "__opencode_default__"
    private static let defaultTitle = "OpenCode 默认"

    private var needle: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredGroups: [(provider: String, models: [OCModel])] {
        guard !needle.isEmpty else { return store.modelsByProvider }
        return store.modelsByProvider.compactMap { group in
            let models = group.models.filter { model in
                model.name.localizedCaseInsensitiveContains(needle)
                    || model.id.localizedCaseInsensitiveContains(needle)
                    || model.providerLabel.localizedCaseInsensitiveContains(needle)
            }
            guard !models.isEmpty else { return nil }
            return (group.provider, models)
        }
    }

    private var showDefault: Bool {
        guard !needle.isEmpty else { return true }
        return Self.defaultTitle.localizedCaseInsensitiveContains(needle)
            || "opencode".localizedCaseInsensitiveContains(needle)
    }

    private var visibleIDs: [String] {
        (showDefault ? [Self.defaultID] : []) + filteredGroups.flatMap { $0.models.map(\.id) }
    }

    private var chosenModel: OCModel? {
        hasPending ? pendingModel : store.selectedModel
    }

    private var selectedID: String {
        chosenModel?.id ?? Self.defaultID
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            currentCard
            searchField
            listCard
            footer
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 16)
        .frame(width: 460, height: 580)
        .background(Theme.bg)
        .task(id: store.connection.isReady) {
            if store.connection.isReady {
                await reload()
            }
        }
        .background(SettingsWindowBinder(window: $hostWindow))
        .onAppear {
            pendingModel = store.selectedModel
            hasPending = true
            searchFocused = true
            installKeys()
            if store.connection.isReady, store.availableModels.isEmpty {
                Task { await reload() }
            }
        }
        .onDisappear {
            pendingModel = store.selectedModel
            hasPending = false
            removeKeys()
        }
        .onChange(of: query) { _, _ in
            highlightedID = visibleIDs.first
        }
    }

    // MARK: - Sections

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text("模型")
                    .font(Theme.serifFont)
                    .foregroundStyle(Theme.text)
                Text("对话将使用所选模型，点击完成后生效")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
            }
            Spacer()
            Button {
                Task { await reload() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
                    .rotationEffect(.degrees(isLoading ? 360 : 0))
                    .animation(
                        isLoading ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default,
                        value: isLoading
                    )
                    .frame(width: 28, height: 28)
                    .background(Theme.faint, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(isLoading || !store.connection.isReady)
            .help("刷新模型列表")
        }
    }

    private var currentCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "cpu")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 34, height: 34)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("当前模型")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textMuted)
                Text(store.selectedModel?.name ?? Self.defaultTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 8)
            Text(store.selectedModel?.providerLabel ?? "本机配置")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.textMuted)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Theme.faint, in: Capsule())
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.hairline)
        )
        .animation(.easeOut(duration: 0.15), value: store.selectedModel?.id)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textMuted)
            TextField("搜索模型名称或 ID", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Theme.text)
                .focused($searchFocused)
                .onSubmit { commitHighlighted() }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textMuted)
                }
                .buttonStyle(.plain)
                .help("清空")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(searchFocused ? Theme.accent.opacity(0.55) : Theme.hairline, lineWidth: 1)
        )
        .animation(.easeOut(duration: 0.12), value: searchFocused)
    }

    private var listCard: some View {
        Group {
            if !store.connection.isReady {
                if store.connection.isConnecting || isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    placeholder("bolt.horizontal.circle", "尚未连上 OpenCode")
                }
            } else if store.availableModels.isEmpty {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    placeholder("tray", "没有可用模型")
                }
            } else if visibleIDs.isEmpty {
                placeholder("magnifyingglass", "没有匹配「\(needle)」的模型")
            } else {
                modelList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.hairline)
        )
    }

    private var modelList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2, pinnedViews: [.sectionHeaders]) {
                    if showDefault {
                        modelRow(nil, title: Self.defaultTitle, subtitle: "由本机配置决定")
                            .padding(.bottom, 4)
                    }
                    ForEach(Array(filteredGroups.enumerated()), id: \.element.provider) { index, group in
                        if index > 0 {
                            Rectangle()
                                .fill(Theme.hairline)
                                .frame(height: 1)
                                .padding(.horizontal, 10)
                                .padding(.top, 8)
                                .padding(.bottom, 2)
                        }
                        Section {
                            ForEach(group.models) { model in
                                modelRow(model, title: model.name, subtitle: model.modelID)
                            }
                        } header: {
                            sectionHeader(
                                group.models.first?.providerLabel ?? group.provider,
                                count: group.models.count
                            )
                        }
                    }
                }
                .padding(6)
            }
            .scrollIndicators(.never)
            .smoothDiscreteWheel()
            .onAppear {
                highlightedID = selectedID
                proxy.scrollTo(selectedID, anchor: .center)
            }
            .onChange(of: highlightedID) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(id)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text("↑↓ 选择 · ⏎ 确认 · esc 清空")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textMuted.opacity(0.8))
            Spacer()
            if !store.availableModels.isEmpty {
                Text("\(store.availableModels.count) 个模型")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textMuted)
            }
            Button {
                commitSelection()
            } label: {
                Text("完成")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Pieces

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
            Text("\(count)")
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.textMuted.opacity(0.8))
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .background(Theme.surface)
    }

    private func modelRow(_ model: OCModel?, title: String, subtitle: String) -> some View {
        let id = model?.id ?? Self.defaultID
        let selected = id == selectedID
        let active = id == (hoveredID ?? highlightedID)
        return Button {
            select(model)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(Theme.monoFont)
                        .foregroundStyle(Theme.textMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.accent)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Theme.selected : (active ? Theme.faint : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? Theme.hairline : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(id)
        .onHover { inside in
            if inside {
                hoveredID = id
            } else if hoveredID == id {
                hoveredID = nil
            }
        }
    }

    private func placeholder(_ symbol: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .light))
            Text(text)
                .font(.system(.callout, design: .serif))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(Theme.textMuted)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Actions

    private func select(_ model: OCModel?) {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            pendingModel = model
            hasPending = true
        }
        highlightedID = model?.id ?? Self.defaultID
    }

    private func commitSelection() {
        store.selectedModel = chosenModel
        dismiss()
    }

    private func moveHighlight(by step: Int) {
        let ids = visibleIDs
        guard !ids.isEmpty else { return }
        hoveredID = nil
        guard let current = highlightedID, let index = ids.firstIndex(of: current) else {
            highlightedID = step > 0 ? ids.first : ids.last
            return
        }
        highlightedID = ids[min(max(index + step, 0), ids.count - 1)]
    }

    private func handleEscape() {
        if query.isEmpty {
            dismiss()
        } else {
            query = ""
        }
    }

    private func installKeys() {
        removeKeys()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard belongsToSettings(event), !isComposing(event) else { return event }
            let flags = event.modifierFlags.intersection([.shift, .control, .option, .command])
            guard flags.isEmpty else { return event }
            switch event.keyCode {
            case 125:
                moveHighlight(by: 1)
                return nil
            case 126:
                moveHighlight(by: -1)
                return nil
            case 36, 76:
                commitHighlighted()
                return nil
            case 53:
                handleEscape()
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeys() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func belongsToSettings(_ event: NSEvent) -> Bool {
        guard let window = event.window, window.isKeyWindow else { return false }
        if let hostWindow { return window === hostWindow }
        return window.title.contains("设置")
    }

    private func isComposing(_ event: NSEvent) -> Bool {
        guard let responder = event.window?.firstResponder else { return false }
        if let textView = responder as? NSTextView {
            return textView.hasMarkedText()
        }
        if let field = responder as? NSTextField,
           let editor = field.currentEditor() as? NSTextView {
            return editor.hasMarkedText()
        }
        return false
    }

    private func commitHighlighted() {
        guard let id = highlightedID ?? visibleIDs.first else { return }
        if id == Self.defaultID {
            select(nil)
        } else if let model = store.availableModels.first(where: { $0.id == id }) {
            select(model)
        }
    }

    private func reload() async {
        isLoading = true
        defer { isLoading = false }
        await store.refreshModels()
    }
}

private struct SettingsWindowBinder: NSViewRepresentable {
    @Binding var window: NSWindow?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { window = view.window }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if window !== nsView.window {
                window = nsView.window
            }
        }
    }
}
