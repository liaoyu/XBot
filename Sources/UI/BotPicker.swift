import SwiftUI
import XBotCore

struct BotPicker: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.openSettings) private var openSettings
    @State private var searching = false
    @State private var showingAppearance = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if searching {
                searchField
            }
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 4) {
                    ForEach(store.visibleBots) { bot in
                        BotRow(
                            bot: bot,
                            preview: store.preview(for: bot),
                            selected: store.selectedBotID == bot.id,
                            busy: store.isBusy(bot),
                            lastActiveAt: bot.lastActiveAt
                        ) {
                            store.selectBot(bot)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            footer
        }
        .frame(width: store.railWidth)
        .background(Theme.rail)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Theme.hairline)
                .frame(width: 1)
                .allowsHitTesting(false)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Color.clear.frame(width: 68)
            Spacer(minLength: 0)
            circleButton(
                symbol: searching ? "xmark" : "magnifyingglass",
                help: searching ? "关闭搜索" : "搜索助手"
            ) {
                withAnimation(.easeOut(duration: 0.15)) {
                    searching.toggle()
                    if !searching {
                        store.botQuery = ""
                    }
                }
            }
            circleButton(symbol: "plus", help: "新建助手") {
                store.createBot()
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
        .background(WindowDragArea())
    }

    private var searchField: some View {
        TextField("搜索助手", text: $store.botQuery)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Theme.selected, in: Capsule())
            .focused($searchFocused)
            .onAppear {
                DispatchQueue.main.async { searchFocused = true }
            }
            .onKeyPress(.escape) {
                withAnimation(.easeOut(duration: 0.15)) {
                    searching = false
                    store.botQuery = ""
                }
                return .handled
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
    }

    private var footer: some View {
        HStack {
            circleButton(
                symbol: store.appearance.symbol,
                help: "外观：\(store.appearance.label)",
                edge: .top
            ) {
                showingAppearance.toggle()
            }
            .popover(isPresented: $showingAppearance, arrowEdge: .bottom) {
                appearanceMenu
            }
            Spacer()
            circleButton(symbol: "gearshape", help: "设置", edge: .top) {
                openSettings()
            }
        }
        .padding(.horizontal, 12)
        // Centers the 30pt buttons on the single-line composer (40pt tall, 18pt bottom inset).
        .padding(.bottom, 23)
        .padding(.top, 8)
    }

    private var appearanceMenu: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(AppearancePreference.allCases) { mode in
                Button {
                    store.appearance = mode
                    DispatchQueue.main.async {
                        showingAppearance = false
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: mode.symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 16)
                        Text(mode.label)
                            .font(.system(size: 13, weight: .medium))
                        Spacer(minLength: 8)
                        if store.appearance == mode {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                        }
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(store.appearance == mode ? Theme.faint : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .frame(width: 168)
        .background(Theme.bg)
    }

    private func circleButton(
        symbol: String,
        help: String,
        edge: HoverHintEdge = .bottom,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.text.opacity(0.72))
                .frame(width: 30, height: 30)
                .background(Theme.selected, in: Circle())
        }
        .buttonStyle(.plain)
        .hoverHint(help, edge: edge)
    }
}

private struct BotRow: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    var bot: Bot
    var preview: String
    var selected: Bool
    var busy: Bool
    var lastActiveAt: Date?
    var action: () -> Void
    @State private var hovering = false
    @State private var confirmDelete = false

    private var isDark: Bool { colorScheme == .dark }

    private var accessibilityName: String {
        if busy { return "\(bot.name)，思考中" }
        guard let lastActiveAt, preview != "还没有消息" else { return bot.name }
        return "\(bot.name)，\(ChatLogic.recentTimeLabel(lastActiveAt))"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(bot.tint.color)
                    Image(systemName: bot.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(bot.tint.onColor)
                }
                .frame(width: 40, height: 40)
                .overlay {
                    Circle()
                        .stroke(selected ? Theme.text.opacity(isDark ? 0.18 : 0.08) : Color.clear, lineWidth: 1.5)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(bot.name)
                            .font(.system(size: 14, weight: selected ? .semibold : .medium))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        if let lastActiveAt, preview != "还没有消息" {
                            TimelineView(.periodic(from: .now, by: 60)) { context in
                                Text(ChatLogic.recentTimeLabel(lastActiveAt, now: context.date))
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textMuted)
                                    .lineLimit(1)
                                    .layoutPriority(1)
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        Text(preview)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textMuted)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if busy {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.7)
                                .frame(width: 14, height: 14)
                        }
                        if bot.pinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Theme.textMuted)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(selected ? Theme.selected : (hovering ? Theme.faint : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? Theme.text.opacity(isDark ? 0.16 : 0.06) : Color.clear, lineWidth: 1)
            )
            .shadow(color: selected ? Color.black.opacity(isDark ? 0.22 : 0.04) : .clear, radius: isDark ? 8 : 4, y: 1)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            Button(bot.pinned ? "取消置顶" : "置顶") {
                store.togglePin(bot)
            }
            Button("编辑") {
                store.editorBot = bot
            }
            Divider()
            Button("删除", role: .destructive) {
                confirmDelete = true
            }
        }
        .confirmationDialog("删除「\(bot.name)」及其知识库？", isPresented: $confirmDelete) {
            Button("删除", role: .destructive) {
                store.deleteBot(bot)
            }
        }
        .accessibilityLabel(accessibilityName)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
