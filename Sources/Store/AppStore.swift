import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import XBotCore

@MainActor
final class AppStore: ObservableObject {
    @Published var bots: [Bot] = []
    @Published var selectedBotID: UUID? {
        didSet { invalidateChatSnapshot() }
    }
    @Published var chats: [UUID: BotChat] = [:]
    @Published var connection: ConnectionState = .idle
    @Published var errorMessage: String?
    @Published var noticeMessage: String?
    @Published var editorBot: Bot?
    @Published var botQuery = ""
    @Published var botPreviews: [UUID: String] = [:]
    @Published var appearance: AppearancePreference {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey)
            Self.applyAppAppearance(appearance)
        }
    }
    @Published var railWidth: CGFloat {
        didSet {
            UserDefaults.standard.set(Double(railWidth), forKey: Self.railWidthKey)
        }
    }
    @Published var availableModels: [OCModel] = []
    @Published var selectedModel: OCModel? {
        didSet { Self.persistModel(selectedModel) }
    }
    @Published var automations: [UUID: [OCAutomation]] = [:]
    @Published var isLoadingAutomations = false
    @Published var automationError: String?

    private static let appearanceKey = "xbot.appearance"
    private static let railWidthKey = "xbot.railWidth"
    private static let modelKey = "xbot.model"

    var client: OpenCodeClient?
    private let events = EventStream()
    private var reconnectTask: Task<Void, Never>?
    private var userPickedBot = false
    private var sessionOwners: [String: UUID] = [:]
    private var loadGenerations: [UUID: UInt64] = [:]
    private var workingTasks: [UUID: Task<Void, Never>] = [:]
    private var connectGeneration: UInt64 = 0
    private var reconnectAttempt = 0
    private var titleHealAttempted: Set<String> = []
    private var noticeTask: Task<Void, Never>?
    private var chatSnapshot: ChatSnapshot?

    private struct ChatSnapshot {
        var botID: UUID
        var chat: BotChat
        var visible: [ChatItem]
        var revision: UInt64
    }

    var selectedBot: Bot? {
        bots.first { $0.id == selectedBotID }
    }

    var currentChat: BotChat {
        snapshot().chat
    }

    var sessions: [OCSession] { currentChat.sessions }
    var selectedSessionID: String? { currentChat.sessionID }
    var draftText: String { currentChat.draftText }
    var draftTools: [ToolItem] { currentChat.draftTools }
    var draftAttachments: [ChatAttachment] { currentChat.draftAttachments }
    var isSending: Bool { currentChat.isSending }
    var showWorking: Bool { currentChat.showWorking }
    var isLoadingHistory: Bool { currentChat.isLoadingHistory }
    var pendingForm: OCForm? { currentChat.pendingForm }
    var hasPendingForm: Bool { pendingForm != nil }
    var contentRevision: UInt64 { snapshot().revision }
    var currentAutomations: [OCAutomation] {
        guard let id = selectedBotID else { return [] }
        return automations[id] ?? []
    }
    var activeAutomationCount: Int {
        currentAutomations.filter { $0.status == .active || $0.running }.count
    }
    var automationSessionIDs: Set<String> {
        AutomationLogic.boundSessionIDs(currentAutomations)
    }

    var composerBinding: Binding<String> {
        Binding(
            get: { self.currentChat.composer },
            set: { self.setComposer($0) }
        )
    }

    var visibleBots: [Bot] {
        let ranked = Self.ranked(bots)
        let query = botQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return ranked }
        return ranked.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    func isBusy(_ bot: Bot) -> Bool {
        chats[bot.id]?.isSending == true
    }

    func preview(for bot: Bot) -> String {
        ChatLogic.sidebarPreview(from: chats[bot.id] ?? BotChat(), stored: botPreviews[bot.id])
    }

    func setRailWidth(_ width: CGFloat) {
        let clamped = Theme.clampedRailWidth(width)
        guard abs(clamped - railWidth) >= 0.5 else { return }
        railWidth = clamped
    }

    var visibleMessages: [ChatItem] {
        snapshot().visible
    }

    private func snapshot() -> ChatSnapshot {
        guard let id = selectedBotID else {
            return ChatSnapshot(botID: UUID(), chat: BotChat(), visible: [], revision: 0)
        }
        if let chatSnapshot, chatSnapshot.botID == id {
            return chatSnapshot
        }
        let chat = chats[id] ?? BotChat()
        let visible = ChatLogic.visibleMessages(from: chat)
        let next = ChatSnapshot(
            botID: id,
            chat: chat,
            visible: visible,
            revision: ChatLogic.contentRevision(from: chat)
        )
        chatSnapshot = next
        return next
    }

    private func invalidateChatSnapshot() {
        chatSnapshot = nil
    }

    init() {
        let stored = UserDefaults.standard.string(forKey: Self.appearanceKey) ?? ""
        appearance = AppearancePreference(rawValue: stored) ?? .system
        if let storedWidth = UserDefaults.standard.object(forKey: Self.railWidthKey) as? Double {
            railWidth = Theme.clampedRailWidth(storedWidth)
        } else {
            railWidth = Theme.railWidth
        }
        Self.applyAppAppearance(appearance)
        selectedModel = Self.loadModel()
        bots = Self.ranked(BotStore.load())
        if let bot = bots.first {
            selectedBotID = bot.id
            chats[bot.id] = BotChat(
                isLoadingHistory: !bot.prefersNewConversation,
                prefersNewConversation: bot.prefersNewConversation
            )
        }
        botPreviews = Dictionary(uniqueKeysWithValues: bots.compactMap { bot in
            guard let preview = bot.preview, !preview.isEmpty else { return nil }
            return (bot.id, preview)
        })
        hydrateSessionOwners()
        TaskNotifier.shared.prepare()
        TaskNotifier.shared.onOpen = { [weak self] botID, sessionID in
            self?.openConversation(botID: botID, sessionID: sessionID)
        }
        events.onEvent = { [weak self] type, data in
            Task { @MainActor in
                self?.handleEvent(type: type, data: data)
            }
        }
        events.onDisconnect = { [weak self] in
            Task { @MainActor in
                self?.scheduleReconnect()
            }
        }
        Task { await connect() }
    }

    func connect() async {
        connectGeneration += 1
        let token = connectGeneration
        reconnectTask?.cancel()
        reconnectTask = nil
        events.stop()
        connection = .connecting
        errorMessage = nil
        do {
            let endpoint = try await OpenCodeService.resolve()
            guard token == connectGeneration else { return }
            let next = OpenCodeClient(endpoint: endpoint)
            client = next
            let info = try await next.info()
            guard token == connectGeneration else { return }
            reconnectAttempt = 0
            events.start(endpoint: endpoint)
            await refreshModels()
            guard token == connectGeneration else { return }
            await refreshPreviews(applyDefaultSelection: !userPickedBot)
            if let id = selectedBotID {
                beginHistoryLoad(botID: id)
            }
            connection = .ready(version: info.version ?? "ok")
            if let id = selectedBotID {
                await refreshSessions(for: id, token: bumpLoad(id))
            }
            await refreshAutomations()
        } catch {
            guard token == connectGeneration else { return }
            if OpenCodeService.findBinary() == nil {
                connection = .missingOpenCode
            } else {
                connection = .failed(error.localizedDescription)
            }
        }
    }

    func selectBot(_ bot: Bot) {
        userPickedBot = true
        guard bot.id != selectedBotID else { return }
        selectedBotID = bot.id
        errorMessage = nil
        beginHistoryLoad(botID: bot.id)
        let token = bumpLoad(bot.id)
        Task {
            await refreshSessions(for: bot.id, token: token)
            await refreshAutomations(for: bot.id)
        }
    }

    func openConversation(botID: UUID, sessionID: String) {
        guard bots.contains(where: { $0.id == botID }) else { return }
        userPickedBot = true
        errorMessage = nil
        selectedBotID = botID
        rememberSession(sessionID, botID: botID)
        persistPrefersNewConversation(false, for: botID)
        mutateChat(botID: botID) { chat in
            chat.sessionID = sessionID
            chat.prefersNewConversation = false
            if !chat.sessions.contains(where: { $0.id == sessionID }) {
                chat.sessions.insert(OCSession(id: sessionID), at: 0)
            }
            if chat.pendingForm?.sessionID != sessionID {
                chat.pendingForm = nil
            }
            if chat.sendingSessionID != sessionID {
                chat.draftText = ""
                chat.draftTools = []
                chat.showWorking = false
            }
            if chat.messages.isEmpty, chat.sendingSessionID != sessionID {
                chat.isLoadingHistory = true
            }
        }
        updatePreview(for: botID)
        Task { await refreshSessions(for: botID, token: bumpLoad(botID)) }
    }

    func createBot() {
        editorBot = BotStore.draftBot(name: "新助手")
    }

    func saveBot(_ bot: Bot, agents: String? = nil) {
        let isNew = !bots.contains { $0.id == bot.id }
        if isNew {
            BotStore.writeSkeleton(for: bot, agents: agents ?? BotStore.defaultAgents(name: bot.name))
        } else if let agents {
            BotStore.saveAgents(agents, for: bot)
        }
        var next = bots
        if let index = next.firstIndex(where: { $0.id == bot.id }) {
            next[index] = bot
        } else {
            next.insert(bot, at: 0)
        }
        bots = Self.ranked(next)
        BotStore.save(bots)
        if isNew {
            userPickedBot = true
            selectedBotID = bot.id
            chats[bot.id] = BotChat()
            if selectedBotID == bot.id {
                invalidateChatSnapshot()
            }
            let token = bumpLoad(bot.id)
            Task { await refreshSessions(for: bot.id, token: token) }
        }
    }

    func discardUnsaved(_ bot: Bot) {
        if !bots.contains(where: { $0.id == bot.id }) {
            BotStore.delete(bot)
        }
    }

    func togglePin(_ bot: Bot) {
        guard let index = bots.firstIndex(where: { $0.id == bot.id }) else { return }
        var next = bots
        next[index].pinned.toggle()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            bots = Self.ranked(next)
        }
        BotStore.save(bots)
    }

    func deleteBot(_ bot: Bot) {
        let directory = bot.directoryPath
        var sessionIDs = Set(BotStore.loadSessionIDs(bot))
        if let chat = chats[bot.id] {
            sessionIDs.formUnion(chat.sessions.map(\.id))
            if let sid = chat.sessionID { sessionIDs.insert(sid) }
            if let sid = chat.sendingSessionID { sessionIDs.insert(sid) }
        }
        workingTasks[bot.id]?.cancel()
        workingTasks[bot.id] = nil
        BotStore.delete(bot)
        bots.removeAll { $0.id == bot.id }
        bots = Self.ranked(bots)
        BotStore.save(bots)
        chats[bot.id] = nil
        automations[bot.id] = nil
        if selectedBotID == bot.id {
            invalidateChatSnapshot()
        }
        loadGenerations[bot.id] = nil
        sessionOwners = sessionOwners.filter { $0.value != bot.id }
        if selectedBotID == bot.id {
            selectedBotID = bots.first?.id
        }
        let nextID = selectedBotID
        Task {
            await purgeOpenCodeSessions(ids: Array(sessionIDs), directory: directory)
            await purgeAutomations(directory: directory)
            if let nextID {
                await refreshSessions(for: nextID, token: bumpLoad(nextID))
                await refreshAutomations(for: nextID)
            }
        }
    }

    private func refreshSessions(for botID: UUID, token: UInt64) async {
        guard let client, connection.isReady else {
            finishHistoryLoad(botID: botID, token: token)
            return
        }
        guard let bot = bots.first(where: { $0.id == botID }) else {
            if token == loadGenerations[botID] {
                mutateChat(botID: botID) { $0 = BotChat() }
            }
            return
        }
        do {
            let knownIDs = BotStore.loadSessionIDs(bot)
            let listed = try await client.listSessions(directory: bot.directoryPath)
            let resolved = await client.appendingKnownSessions(listed, knownIDs: knownIDs)
            guard token == loadGenerations[botID] else { return }
            for sessionID in resolved.missing {
                forgetSession(sessionID, botID: botID)
            }
            let remainingKnown = knownIDs.filter { id in
                !resolved.missing.contains(id)
            }
            let mine = ChatLogic.mergingTitles(
                incoming: ChatLogic.sessions(in: resolved.sessions, botPath: bot.directoryPath, knownIDs: remainingKnown),
                existing: chats[botID]?.sessions ?? []
            )
            for session in mine {
                sessionOwners[session.id] = botID
            }
            let keepBlank = wantsBlankConversation(botID)
                && chats[botID]?.sessionID == nil
                && chats[botID]?.isSending != true
            let currentID = chats[botID]?.sessionID
            let selected = keepBlank ? nil : (mine.first(where: { $0.id == currentID }) ?? mine.first)
            let sendingThis = chats[botID]?.isSending == true
                && chats[botID]?.sendingSessionID == selected?.id
            var loaded: [ChatItem] = []
            var running = false
            if let selected, !sendingThis {
                loaded = (try? await client.messages(sessionID: selected.id)) ?? []
                guard token == loadGenerations[botID] else { return }
                running = await isActive(sessionID: selected.id) || ChatLogic.looksInFlight(loaded)
                guard token == loadGenerations[botID] else { return }
            }
            mutateChat(botID: botID) { chat in
                chat.sessions = mine
                if wantsBlankConversation(botID), chat.sessionID == nil {
                    chat.isLoadingHistory = false
                    return
                }
                if let current = chat.sessionID, mine.contains(where: { $0.id == current }) == false {
                    chat.isLoadingHistory = false
                    return
                }
                chat.sessionID = selected?.id
                if chat.pendingForm?.sessionID != selected?.id {
                    chat.pendingForm = nil
                }
                if !sendingThis {
                    applyLoadedMessages(&chat, items: loaded, sessionID: selected?.id, running: running)
                } else {
                    chat.isLoadingHistory = false
                }
            }
            if let selected {
                await loadPendingForm(botID: botID, sessionID: selected.id)
                guard token == loadGenerations[botID] else { return }
            }
            updatePreview(for: botID)
            if let selected, let updated = selected.updatedAt {
                touch(botID, at: updated)
            }
        } catch {
            finishHistoryLoad(botID: botID, token: token)
            if token == loadGenerations[botID], selectedBotID == botID {
                errorMessage = error.localizedDescription
            }
        }
    }

    func selectSession(_ session: OCSession) {
        guard let botID = selectedBotID else { return }
        rememberSession(session.id, botID: botID)
        persistPrefersNewConversation(false, for: botID)
        let keepDraft = currentChat.isSending && currentChat.sendingSessionID == session.id
        mutateChat(botID: botID) { chat in
            chat.sessionID = session.id
            chat.prefersNewConversation = false
            if !chat.sessions.contains(where: { $0.id == session.id }) {
                chat.sessions.insert(session, at: 0)
            }
            if chat.pendingForm?.sessionID != session.id {
                chat.pendingForm = nil
            }
            if !keepDraft {
                chat.draftText = ""
                chat.draftTools = []
                chat.showWorking = false
                chat.messages = []
                chat.isLoadingHistory = true
            }
        }
        if !keepDraft {
            Task { await loadMessages(for: botID, sessionID: session.id) }
        } else {
            Task { await loadPendingForm(botID: botID, sessionID: session.id) }
            updatePreview(for: botID)
        }
    }

    func requestNewConversation() async {
        guard selectedBot != nil else { return }
        if isBlankConversation {
            showNotice("已经是新对话")
            return
        }
        await startNewConversation()
    }

    private func startNewConversation() async {
        guard let bot = selectedBot else { return }
        _ = bumpLoad(bot.id)
        workingTasks[bot.id]?.cancel()
        mutateChat(botID: bot.id) { chat in
            chat.sessionID = nil
            chat.messages = []
            chat.draftText = ""
            chat.draftTools = []
            chat.isSending = false
            chat.showWorking = false
            chat.sendingSessionID = nil
            chat.pendingForm = nil
            chat.prefersNewConversation = true
            chat.isLoadingHistory = false
        }
        persistPrefersNewConversation(true, for: bot.id)
        setPreview("", for: bot.id)
        touch(bot.id, at: Date())
    }

    private var isBlankConversation: Bool {
        currentChat.messages.isEmpty && !currentChat.isSending
    }

    func showNotice(_ message: String) {
        noticeTask?.cancel()
        noticeMessage = message
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            self?.noticeMessage = nil
        }
    }

    func deleteConversation(_ session: OCSession) async {
        guard let botID = selectedBotID, let client else { return }
        let wasCurrent = currentChat.sessionID == session.id
        if currentChat.sendingSessionID == session.id {
            try? await client.interrupt(sessionID: session.id)
            workingTasks[botID]?.cancel()
        }
        do {
            try await client.deleteSession(sessionID: session.id)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        forgetSession(session.id, botID: botID)
        var remaining: [OCSession] = []
        mutateChat(botID: botID) { chat in
            chat.sessions.removeAll { $0.id == session.id }
            remaining = chat.sessions
            if chat.sessionID == session.id {
                chat.sessionID = remaining.first?.id
                chat.messages = []
                chat.draftText = ""
                chat.draftTools = []
                chat.isSending = false
                chat.showWorking = false
                chat.sendingSessionID = nil
                chat.pendingForm = nil
            }
        }
        if wasCurrent {
            if let next = remaining.first {
                selectSession(next)
            } else {
                setPreview("", for: botID)
                await startNewConversation()
            }
        } else {
            updatePreview(for: botID)
        }
        await deleteAutomations(boundTo: [session.id], botID: botID)
    }

    func clearConversations() async {
        guard let botID = selectedBotID, let client else { return }
        let sessions = currentChat.sessions
        guard !sessions.isEmpty else { return }
        errorMessage = nil
        if currentChat.isSending, let sid = currentChat.sendingSessionID {
            try? await client.interrupt(sessionID: sid)
            workingTasks[botID]?.cancel()
        }
        await startNewConversation()
        var firstError: String?
        var deletedIDs = Set<String>()
        for session in sessions {
            do {
                try await client.deleteSession(sessionID: session.id)
                forgetSession(session.id, botID: botID)
                deletedIDs.insert(session.id)
            } catch {
                if firstError == nil {
                    firstError = error.localizedDescription
                }
            }
        }
        mutateChat(botID: botID) { chat in
            chat.sessions.removeAll { session in
                deletedIDs.contains(session.id)
            }
        }
        if let firstError {
            errorMessage = firstError
        }
        updatePreview(for: botID)
        await deleteAutomations(boundTo: deletedIDs, botID: botID)
    }

    func refreshPreviews(applyDefaultSelection: Bool = false) async {
        guard let client, connection.isReady else { return }
        let snapshot = bots
        var results: [UUID: (preview: String?, updated: Date?, missing: [String], skipped: Bool)] = [:]
        await withTaskGroup(of: (UUID, String?, Date?, [String], Bool).self) { group in
            for bot in snapshot {
                let id = bot.id
                let directory = bot.directoryPath
                let skipLatest = bot.prefersNewConversation
                group.addTask {
                    let knownIDs = BotStore.loadSessionIDs(bot)
                    let listed = (try? await client.listSessions(directory: directory)) ?? []
                    let resolved = await client.appendingKnownSessions(listed, knownIDs: knownIDs)
                    if skipLatest {
                        return (id, nil, nil, resolved.missing, true)
                    }
                    let remainingKnown = knownIDs.filter { !resolved.missing.contains($0) }
                    guard let session = ChatLogic.latestSession(
                        in: resolved.sessions,
                        botPath: directory,
                        knownIDs: remainingKnown
                    ) else {
                        return (id, nil, nil, resolved.missing, false)
                    }
                    let items = (try? await client.messages(sessionID: session.id)) ?? []
                    return (id, ChatLogic.lastPreview(from: items), session.updatedAt, resolved.missing, false)
                }
            }
            for await (id, preview, updated, missing, skipped) in group {
                results[id] = (preview, updated, missing, skipped)
            }
        }
        var nextPreviews = botPreviews
        var nextBots = bots
        for index in nextBots.indices {
            let botID = nextBots[index].id
            guard let result = results[botID] else { continue }
            for sessionID in result.missing {
                forgetSession(sessionID, botID: botID)
            }
            if result.skipped
                || nextBots[index].prefersNewConversation
                || chats[botID]?.prefersNewConversation == true {
                continue
            }
            let sending = chats[botID]?.isSending == true
            if let preview = result.preview, !preview.isEmpty {
                nextPreviews[botID] = preview
                nextBots[index].preview = preview
            } else if !sending {
                nextPreviews[botID] = ""
                nextBots[index].preview = nil
            }
            if let updated = result.updated {
                let current = nextBots[index].lastActiveAt ?? .distantPast
                if updated > current {
                    nextBots[index].lastActiveAt = updated
                }
            } else if nextBots[index].lastActiveAt == nil {
                nextBots[index].lastActiveAt = nextBots[index].createdAt
            }
        }
        botPreviews = nextPreviews
        bots = Self.ranked(nextBots)
        BotStore.save(bots)
        if applyDefaultSelection, !userPickedBot, let first = bots.first {
            selectedBotID = first.id
        }
    }

    func send() async {
        let text = currentChat.composer.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = currentChat.draftAttachments
        guard !text.isEmpty || !files.isEmpty, let client, let bot = selectedBot else { return }
        guard chats[bot.id]?.isSending != true, chats[bot.id]?.pendingForm == nil else { return }
        recordPromptAndClearComposer()
        errorMessage = nil

        do {
            let title = ChatLogic.sessionTitle(text: text, files: files)
            let sessionID = try await ensureSession(client: client, bot: bot, title: title)
            persistPromptHistory(botID: bot.id, sessionID: sessionID)
            mutateChat(botID: bot.id) { chat in
                chat.messages.append(ChatItem(id: UUID().uuidString, kind: .user(text), attachments: files, sentAt: Date()))
            }
            updatePreview(for: bot.id)
            touch(bot.id, at: Date())
            beginSending(botID: bot.id, sessionID: sessionID)
            if let selectedModel {
                do {
                    try await client.switchModel(sessionID: sessionID, model: selectedModel)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            try await client.prompt(sessionID: sessionID, text: text, files: files)
        } catch {
            mutateChat(botID: bot.id) { chat in
                chat.isSending = false
                chat.showWorking = false
                chat.sendingSessionID = nil
            }
            errorMessage = error.localizedDescription
        }
    }

    func pickAttachments() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.item]
        panel.prompt = "添加"
        guard panel.runModal() == .OK else { return }
        addAttachments(from: panel.urls)
    }

    func addAttachments(from urls: [URL]) {
        var next: [ChatAttachment] = []
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer {
                if access { url.stopAccessingSecurityScopedResource() }
            }
            do {
                next.append(try attachment(from: url))
            } catch {
                errorMessage = error.localizedDescription
                return
            }
        }
        appendDraftAttachments(next)
    }

    func addPastedImage(_ image: NSImage) {
        do {
            appendDraftAttachments([try attachment(from: image)])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func pasteClipboardAttachments() -> Bool {
        guard connection.isReady, !hasPendingForm else { return false }
        let board = NSPasteboard.general
        let fileURLs = clipboardFileURLs(from: board)
        if !fileURLs.isEmpty {
            addAttachments(from: fileURLs)
            return true
        }
        if let image = clipboardImage(from: board) {
            addPastedImage(image)
            return true
        }
        return false
    }

    func removeAttachment(_ id: String) {
        guard let botID = selectedBotID else { return }
        mutateChat(botID: botID, affectsTranscript: false) { chat in
            chat.draftAttachments.removeAll { $0.id == id }
        }
    }

    func ensureSession(client: OpenCodeClient, bot: Bot, title: String) async throws -> String {
        if let existing = chats[bot.id]?.sessionID {
            rememberSession(existing, botID: bot.id)
            persistPrefersNewConversation(false, for: bot.id)
            mutateChat(botID: bot.id) { chat in
                chat.sessionID = existing
                chat.prefersNewConversation = false
            }
            healPlaceholderTitle(botID: bot.id, sessionID: existing)
            mutateChat(botID: bot.id) { chat in
                chat.sessions = ChatLogic.adoptingTitle(chat.sessions, id: existing, proposed: title)
            }
            return existing
        }
        let session = try await client.createSession(
            directory: bot.directoryPath,
            title: nil,
            model: selectedModel
        )
        rememberSession(session.id, botID: bot.id)
        persistPrefersNewConversation(false, for: bot.id)
        mutateChat(botID: bot.id) { chat in
            chat.sessionID = session.id
            chat.prefersNewConversation = false
            if chat.sessions.contains(where: { $0.id == session.id }) {
                chat.sessions = chat.sessions.map { $0.id == session.id ? session : $0 }
            } else {
                chat.sessions.insert(session, at: 0)
            }
            chat.sessions = ChatLogic.adoptingTitle(chat.sessions, id: session.id, proposed: title)
        }
        return session.id
    }

    func createAutomationSession(client: OpenCodeClient, bot: Bot, title: String) async throws -> String {
        let session = try await client.createSession(
            directory: bot.directoryPath,
            title: nil,
            model: selectedModel
        )
        rememberSession(session.id, botID: bot.id)
        mutateChat(botID: bot.id) { chat in
            if chat.sessions.contains(where: { $0.id == session.id }) {
                chat.sessions = chat.sessions.map { $0.id == session.id ? session : $0 }
            } else {
                chat.sessions.insert(session, at: 0)
            }
            chat.sessions = ChatLogic.adoptingTitle(chat.sessions, id: session.id, proposed: title)
        }
        return session.id
    }

    private func touch(_ botID: UUID, at date: Date) {
        guard let index = bots.firstIndex(where: { $0.id == botID }) else { return }
        let current = bots[index].lastActiveAt ?? .distantPast
        guard date >= current else { return }
        bots[index].lastActiveAt = date
        bots = Self.ranked(bots)
        BotStore.save(bots)
    }

    private static func ranked(_ bots: [Bot]) -> [Bot] {
        bots.sorted { left, right in
            if left.pinned != right.pinned {
                return left.pinned && !right.pinned
            }
            let leftActive = left.lastActiveAt ?? .distantPast
            let rightActive = right.lastActiveAt ?? .distantPast
            if leftActive != rightActive {
                return leftActive > rightActive
            }
            return left.createdAt > right.createdAt
        }
    }

    private func updatePreview(for botID: UUID) {
        let chat = chats[botID] ?? BotChat()
        setPreview(ChatLogic.lastPreview(from: chat.messages) ?? "", for: botID)
    }

    private func setPreview(_ preview: String, for botID: UUID) {
        let next = preview.trimmingCharacters(in: .whitespacesAndNewlines)
        botPreviews[botID] = next
        guard let index = bots.firstIndex(where: { $0.id == botID }) else { return }
        let stored = bots[index].preview ?? ""
        guard stored != next else { return }
        bots[index].preview = next.isEmpty ? nil : next
        BotStore.save(bots)
    }

    private func wantsBlankConversation(_ botID: UUID) -> Bool {
        chats[botID]?.prefersNewConversation == true
            || bots.first(where: { $0.id == botID })?.prefersNewConversation == true
    }

    private func persistPrefersNewConversation(_ value: Bool, for botID: UUID) {
        guard let index = bots.firstIndex(where: { $0.id == botID }) else { return }
        guard bots[index].prefersNewConversation != value else { return }
        bots[index].prefersNewConversation = value
        BotStore.save(bots)
    }

    func stop() async {
        guard let client, let botID = selectedBotID else { return }
        let sessionID = currentChat.sendingSessionID ?? currentChat.sessionID
        guard let sessionID else { return }
        if let form = chats[botID]?.pendingForm {
            try? await client.cancelForm(sessionID: form.sessionID, formID: form.id)
        }
        try? await client.interrupt(sessionID: sessionID)
        workingTasks[botID]?.cancel()
        mutateChat(botID: botID) { chat in
            chat.isSending = false
            chat.showWorking = false
            chat.draftText = ""
            chat.draftTools = []
            chat.sendingSessionID = nil
            chat.pendingForm = nil
        }
        await loadMessages(for: botID, sessionID: sessionID, resumeIfActive: false)
        updatePreview(for: botID)
    }

    private func loadMessages(for botID: UUID, sessionID: String, resumeIfActive: Bool = true) async {
        guard let client else {
            mutateChat(botID: botID) { chat in
                guard chat.sessionID == sessionID else { return }
                chat.isLoadingHistory = false
            }
            return
        }
        do {
            let items = try await client.messages(sessionID: sessionID)
            var running = false
            if resumeIfActive {
                running = await isActive(sessionID: sessionID) || ChatLogic.looksInFlight(items)
            }
            mutateChat(botID: botID) { chat in
                guard chat.sessionID == sessionID else { return }
                if chat.isSending, chat.sendingSessionID == sessionID {
                    chat.isLoadingHistory = false
                    return
                }
                applyLoadedMessages(&chat, items: items, sessionID: sessionID, running: running)
            }
            if chats[botID]?.sessionID == sessionID {
                updatePreview(for: botID)
            }
            if resumeIfActive {
                await loadPendingForm(botID: botID, sessionID: sessionID)
            }
            healPlaceholderTitle(botID: botID, sessionID: sessionID, items: items)
        } catch {
            mutateChat(botID: botID) { chat in
                guard chat.sessionID == sessionID else { return }
                chat.isLoadingHistory = false
            }
            if chats[botID]?.sessionID == sessionID,
               selectedBotID == botID,
               (error as? OpenCodeError)?.isNotFound != true {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func applyLoadedMessages(
        _ chat: inout BotChat,
        items: [ChatItem],
        sessionID: String?,
        running: Bool
    ) {
        if running, let sessionID {
            let resumed = ChatLogic.resumeSending(from: items)
            chat.messages = resumed.messages
            chat.draftText = resumed.draftText
            chat.draftTools = resumed.draftTools
            chat.isSending = true
            chat.showWorking = resumed.showWorking
            chat.sendingSessionID = sessionID
        } else {
            chat.messages = items
            chat.draftText = ""
            chat.draftTools = []
            chat.isSending = false
            chat.showWorking = false
            chat.sendingSessionID = nil
        }
        chat.isLoadingHistory = false
    }

    private func beginHistoryLoad(botID: UUID) {
        mutateChat(botID: botID) { chat in
            if wantsBlankConversation(botID), chat.sessionID == nil { return }
            if !chat.messages.isEmpty || chat.isSending { return }
            chat.isLoadingHistory = true
        }
    }

    private func finishHistoryLoad(botID: UUID, token: UInt64) {
        guard token == loadGenerations[botID] else { return }
        mutateChat(botID: botID) { chat in
            chat.isLoadingHistory = false
        }
    }

    private func isActive(sessionID: String) async -> Bool {
        guard let client else { return false }
        let ids = (try? await client.listActiveSessions()) ?? []
        return ids.contains(sessionID)
    }

    private func beginSending(botID: UUID, sessionID: String) {
        mutateChat(botID: botID) { chat in
            chat.isSending = true
            chat.showWorking = false
            chat.draftText = ""
            chat.draftTools = []
            chat.sendingSessionID = sessionID
        }
        scheduleWorkingHint(botID: botID, sessionID: sessionID)
    }

    private func scheduleWorkingHint(botID: UUID, sessionID: String) {
        workingTasks[botID]?.cancel()
        workingTasks[botID] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self else { return }
            self.mutateChat(botID: botID) { chat in
                guard chat.isSending, chat.sendingSessionID == sessionID,
                      chat.draftText.isEmpty, chat.draftTools.isEmpty, chat.pendingForm == nil else { return }
                chat.showWorking = true
            }
        }
    }

    private func adoptSending(botID: UUID, sessionID: String) {
        mutateChat(botID: botID) { chat in
            guard !chat.isSending || chat.sendingSessionID != sessionID else { return }
            chat.isSending = true
            chat.sendingSessionID = sessionID
            if chat.sessionID == sessionID, chat.draftText.isEmpty, chat.draftTools.isEmpty, chat.pendingForm == nil {
                chat.showWorking = true
            }
        }
    }

    func submitForm(_ form: OCForm, draft: FormDraft) async {
        guard let client, FormParsing.canSubmit(form, draft: draft) else { return }
        errorMessage = nil
        do {
            try await client.replyForm(
                sessionID: form.sessionID,
                formID: form.id,
                answer: FormParsing.answerPayload(form, draft: draft)
            )
            clearPendingForm(form)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissForm(_ form: OCForm) async {
        guard let client else { return }
        errorMessage = nil
        do {
            try await client.cancelForm(sessionID: form.sessionID, formID: form.id)
            clearPendingForm(form)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleEvent(type: String, data: [String: Any]) {
        if handleAutomationEvent(type: type, data: data) {
            return
        }
        if type == "permission.asked" {
            if let sessionID = data["sessionID"] as? String,
               let requestID = data["id"] as? String {
                Task { try? await self.client?.replyPermission(sessionID: sessionID, requestID: requestID) }
            }
            return
        }

        if type == "form.created" {
            if let form = FormParsing.form(from: data) {
                adoptForm(form)
                notifyQuestion(form)
            }
            return
        }

        if type == "form.replied" || type == "form.cancelled" {
            if let formID = ChatLogic.eventFormID(from: data) {
                clearPendingForm(id: formID, sessionID: ChatLogic.eventSessionID(from: data))
            }
            return
        }

        if type == "session.deleted" {
            applyRemoteSessionDeleted(data)
            Task { await refreshPreviews() }
            return
        }

        if type == "session.renamed" || type == "session.created" || type == "session.updated" || type == "session.moved" {
            if let sessionID = ChatLogic.eventSessionID(from: data) ?? data["sessionID"] as? String {
                let botID = owner(for: sessionID)
                    ?? ChatLogic.eventDirectory(from: data).flatMap { owner(forDirectory: $0) }
                if let botID {
                    rememberSession(sessionID, botID: botID)
                    if let title = ChatLogic.eventSessionTitle(from: data),
                       !ChatLogic.isPlaceholderTitle(title) {
                        mutateChat(botID: botID) { chat in
                            chat.sessions = ChatLogic.renaming(chat.sessions, id: sessionID, title: title)
                        }
                    }
                    if type == "session.moved" {
                        let token = bumpLoad(botID)
                        Task { await refreshSessions(for: botID, token: token) }
                    }
                    if type == "session.created" {
                        Task { await refreshAutomations(for: botID) }
                    }
                }
            }
            Task { await refreshPreviews() }
            return
        }

        let sessionID = ChatLogic.eventSessionID(from: data) ?? data["sessionID"] as? String
        guard let sessionID, let botID = owner(for: sessionID) else {
            return
        }

        let viewing = chats[botID]?.sessionID == sessionID
        let sending = chats[botID]?.sendingSessionID == sessionID

        switch type {
        case "session.text.delta":
            if viewing, let delta = data["delta"] as? String {
                adoptSending(botID: botID, sessionID: sessionID)
                mutateChat(botID: botID) { chat in
                    chat.draftText += delta
                    chat.showWorking = false
                }
            }
        case "session.tool.input.started":
            if viewing, let id = data["id"] as? String {
                adoptSending(botID: botID, sessionID: sessionID)
                let name = (data["name"] as? String) ?? "tool"
                var tool = MessageParsing.toolItem(id: id, name: name, state: data["state"] as? [String: Any])
                tool.status = "running"
                mutateChat(botID: botID) { chat in
                    if let index = chat.draftTools.firstIndex(where: { $0.id == id }) {
                        chat.draftTools[index] = tool
                    } else {
                        chat.draftTools.append(tool)
                    }
                    chat.showWorking = false
                }
            }
        case "session.tool.success", "session.tool.failed":
            if viewing, let id = data["id"] as? String {
                let name = (data["name"] as? String) ?? "tool"
                var tool = MessageParsing.toolItem(id: id, name: name, state: data["state"] as? [String: Any])
                tool.status = type == "session.tool.success" ? "completed" : "error"
                mutateChat(botID: botID) { chat in
                    if let index = chat.draftTools.firstIndex(where: { $0.id == id }) {
                        if tool.detail.isEmpty { tool.detail = chat.draftTools[index].detail }
                        if tool.input.isEmpty { tool.input = chat.draftTools[index].input }
                        chat.draftTools[index] = tool
                    } else {
                        chat.draftTools.append(tool)
                    }
                }
            }
        case "session.execution.succeeded", "session.execution.failed", "session.execution.interrupted":
            workingTasks[botID]?.cancel()
            let outcome: TaskNotice.Outcome
            switch type {
            case "session.execution.failed":
                outcome = .failed
            case "session.execution.interrupted":
                outcome = .interrupted
            default:
                outcome = .succeeded
            }
            let botName = bots.first(where: { $0.id == botID })?.name ?? "XBot"
            let sessionTitle = chats[botID]?.sessions.first(where: { $0.id == sessionID })?.title
            let draftPreview = chats[botID]?.draftText
            Task {
                mutateChat(botID: botID) { chat in
                    if chat.sendingSessionID == sessionID {
                        chat.isSending = false
                        chat.showWorking = false
                        chat.sendingSessionID = nil
                        if chat.sessionID == sessionID {
                            chat.draftText = ""
                            chat.draftTools = []
                            chat.pendingForm = nil
                        } else if chat.pendingForm?.sessionID == sessionID {
                            chat.pendingForm = nil
                        }
                    }
                }
                if viewing || sending {
                    await loadMessages(for: botID, sessionID: sessionID, resumeIfActive: false)
                }
                updatePreview(for: botID)
                touch(botID, at: Date())
                notifyTaskFinished(
                    botID: botID,
                    sessionID: sessionID,
                    botName: botName,
                    sessionTitle: sessionTitle,
                    draftPreview: draftPreview,
                    outcome: outcome
                )
                await refreshAutomations(for: botID)
            }
        default:
            break
        }
    }

    func refreshModels() async {
        guard let client, connection.isReady else { return }
        let extraRetries = 2
        for attempt in 0...extraRetries {
            do {
                let models = try await client.listModels()
                if Task.isCancelled { return }
                if !models.isEmpty || attempt == extraRetries {
                    applyModels(models)
                    return
                }
            } catch {
                if Task.isCancelled || Self.isCancellation(error) { return }
                if attempt == extraRetries { return }
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard connection.isReady else { return }
        }
    }

    private func applyModels(_ models: [OCModel]) {
        availableModels = models
        if let selectedModel, !availableModels.contains(selectedModel) {
            if let match = availableModels.first(where: { $0.id == selectedModel.id }) {
                self.selectedModel = match
            }
        }
    }

    var modelsByProvider: [(provider: String, models: [OCModel])] {
        let groups = Dictionary(grouping: availableModels, by: \.providerID)
        return groups.keys.sorted().map { key in
            (
                provider: key,
                models: (groups[key] ?? []).sorted {
                    $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
            )
        }
    }

    static func applyAppAppearance(_ preference: AppearancePreference) {
        switch preference {
        case .system:
            NSApp.appearance = nil
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return true }
        return false
    }

    private static func persistModel(_ model: OCModel?) {
        if let model, let data = try? JSONEncoder().encode(model) {
            UserDefaults.standard.set(data, forKey: modelKey)
        } else {
            UserDefaults.standard.removeObject(forKey: modelKey)
        }
    }

    private static func loadModel() -> OCModel? {
        guard let data = UserDefaults.standard.data(forKey: modelKey) else { return nil }
        return try? JSONDecoder().decode(OCModel.self, from: data)
    }

    private func scheduleReconnect() {
        guard connection.isReady else { return }
        reconnectTask?.cancel()
        reconnectAttempt += 1
        let delay = min(pow(2.0, Double(reconnectAttempt - 1)), 8)
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.connect()
        }
    }

    private func bumpLoad(_ botID: UUID) -> UInt64 {
        let next = (loadGenerations[botID] ?? 0) + 1
        loadGenerations[botID] = next
        return next
    }

    private func loadPendingForm(botID: UUID, sessionID: String) async {
        guard let client else { return }
        do {
            let forms = try await client.listForms(sessionID: sessionID)
            mutateChat(botID: botID) { chat in
                guard chat.sessionID == sessionID else { return }
                if let form = forms.first {
                    chat.pendingForm = form
                    chat.showWorking = false
                    if !chat.isSending {
                        chat.isSending = true
                        chat.sendingSessionID = sessionID
                    }
                } else if chat.pendingForm?.sessionID == sessionID {
                    chat.pendingForm = nil
                }
            }
        } catch {
            return
        }
    }

    private func adoptForm(_ form: OCForm) {
        guard let botID = owner(for: form.sessionID) else { return }
        rememberSession(form.sessionID, botID: botID)
        mutateChat(botID: botID) { chat in
            guard chat.sessionID == form.sessionID else { return }
            chat.pendingForm = form
            chat.showWorking = false
            chat.isSending = true
            chat.sendingSessionID = form.sessionID
        }
    }

    private func clearPendingForm(_ form: OCForm) {
        clearPendingForm(id: form.id, sessionID: form.sessionID)
    }

    private func clearPendingForm(id: String, sessionID: String?) {
        let botID = sessionID.flatMap { owner(for: $0) } ?? selectedBotID
        guard let botID else { return }
        mutateChat(botID: botID) { chat in
            guard chat.pendingForm?.id == id else { return }
            chat.pendingForm = nil
        }
    }

    private func healPlaceholderTitle(botID: UUID, sessionID: String, items: [ChatItem] = []) {
        let original = chats[botID]?.sessions.first(where: { $0.id == sessionID })?.title
        guard ChatLogic.isPlaceholderTitle(original) else { return }
        if let user = items.first(where: { !ChatLogic.previewText($0).isEmpty }),
           case .user = user.kind {
            mutateChat(botID: botID) { chat in
                chat.sessions = ChatLogic.adoptingTitle(chat.sessions, id: sessionID, proposed: ChatLogic.previewText(user))
            }
        }
        let stored = original?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !stored.isEmpty, titleHealAttempted.insert(sessionID).inserted else { return }
        Task { try? await client?.updateSessionTitle(sessionID: sessionID, title: "") }
    }

    private func setComposer(_ text: String) {
        guard let botID = selectedBotID else { return }
        mutateChat(botID: botID, affectsTranscript: false) { chat in
            PromptHistory.noteComposerChange(text, recall: &chat.promptRecall)
            chat.composer = text
        }
    }

    func resetPromptRecall() {
        guard let botID = selectedBotID else { return }
        mutateChat(botID: botID, affectsTranscript: false) { chat in
            chat.promptRecall = PromptRecall()
        }
    }

    /// Returns the composer text after handling ↑/↓. `nil` means the arrow should move the caret.
    func stepPromptHistory(up: Bool, text: String) -> String? {
        guard let botID = selectedBotID else { return nil }
        var next: String?
        mutateChat(botID: botID, affectsTranscript: false) { chat in
            guard let applied = PromptHistory.applyArrow(
                up: up,
                composer: text,
                entries: chat.promptHistory,
                recall: chat.promptRecall
            ) else { return }
            chat.composer = applied.text
            chat.promptRecall = applied.recall
            next = applied.text
        }
        return next
    }

    private func recordPromptAndClearComposer() {
        guard let botID = selectedBotID else { return }
        var persist: (sessionID: String, entries: [String])?
        mutateChat(botID: botID, affectsTranscript: false) { chat in
            _ = PromptHistory.record(chat.composer, into: &chat.promptHistory)
            chat.composer = ""
            chat.draftAttachments = []
            chat.promptRecall = PromptRecall()
            if let sessionID = chat.sessionID, !sessionID.isEmpty {
                persist = (sessionID, chat.promptHistory)
            }
        }
        if let persist, let bot = bots.first(where: { $0.id == botID }) {
            BotStore.savePromptHistory(persist.entries, sessionID: persist.sessionID, for: bot)
        }
    }

    private func persistPromptHistory(botID: UUID, sessionID: String) {
        guard !sessionID.isEmpty else { return }
        var entries: [String] = []
        mutateChat(botID: botID, affectsTranscript: false) { chat in
            entries = chat.promptHistory
        }
        guard let bot = bots.first(where: { $0.id == botID }) else { return }
        BotStore.savePromptHistory(entries, sessionID: sessionID, for: bot)
    }

    private func appendDraftAttachments(_ files: [ChatAttachment]) {
        guard let botID = selectedBotID, !files.isEmpty else { return }
        mutateChat(botID: botID, affectsTranscript: false) { chat in
            var seen = Set(chat.draftAttachments.map(\.uri))
            for file in files {
                guard !seen.contains(file.uri) else { continue }
                guard chat.draftAttachments.count < ChatLogic.maxAttachments else {
                    errorMessage = "一次最多添加 \(ChatLogic.maxAttachments) 个附件"
                    return
                }
                seen.insert(file.uri)
                chat.draftAttachments.append(file)
            }
        }
    }

    private func attachment(from url: URL) throws -> ChatAttachment {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        if values.isDirectory == true {
            throw OpenCodeError(message: "不能添加文件夹")
        }
        let size = values.fileSize ?? 0
        if size > ChatLogic.maxAttachmentBytes {
            throw OpenCodeError(message: "「\(url.lastPathComponent)」超过 20 MB")
        }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
            ?? ChatLogic.mimeType(forFileName: url.lastPathComponent)
        return ChatAttachment(name: url.lastPathComponent, mime: mime, uri: url.absoluteString)
    }

    private func clipboardFileURLs(from board: NSPasteboard) -> [URL] {
        let urls = board.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL] ?? []
        return urls.filter { url in
            var isDirectory: ObjCBool = false
            return url.isFileURL
                && FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
                && !isDirectory.boolValue
        }
    }

    private func clipboardImage(from board: NSPasteboard) -> NSImage? {
        let types: [NSPasteboard.PasteboardType] = [
            .png,
            .tiff,
            NSPasteboard.PasteboardType("public.jpeg"),
            NSPasteboard.PasteboardType("public.heic"),
        ]
        for type in types {
            if let data = board.data(forType: type), let image = NSImage(data: data) {
                return image
            }
        }
        if NSImage.canInit(with: board) {
            return NSImage(pasteboard: board)
        }
        return nil
    }

    private func attachment(from image: NSImage) throws -> ChatAttachment {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            throw OpenCodeError(message: "无法读取图片")
        }
        if png.count > ChatLogic.maxAttachmentBytes {
            throw OpenCodeError(message: "图片超过 20 MB")
        }
        return ChatAttachment(
            name: "image.png",
            mime: "image/png",
            uri: "data:image/png;base64,\(png.base64EncodedString())"
        )
    }

    func mutateChat(botID: UUID, affectsTranscript: Bool = true, _ body: (inout BotChat) -> Void) {
        var chat = chats[botID] ?? BotChat(
            prefersNewConversation: bots.first(where: { $0.id == botID })?.prefersNewConversation == true
        )
        hydratePromptHistory(botID: botID, chat: &chat)
        body(&chat)
        hydratePromptHistory(botID: botID, chat: &chat)
        chats[botID] = chat
        if selectedBotID == botID {
            if affectsTranscript {
                invalidateChatSnapshot()
            } else if var snap = chatSnapshot, snap.botID == botID {
                snap.chat = chat
                chatSnapshot = snap
            }
        }
        if let sid = chat.sessionID {
            sessionOwners[sid] = botID
        }
        if let sid = chat.sendingSessionID {
            sessionOwners[sid] = botID
        }
    }

    private func hydratePromptHistory(botID: UUID, chat: inout BotChat) {
        let key = chat.sessionID
        if chat.promptHistoryKey != key {
            let previous = chat.promptHistory
            let previousKey = chat.promptHistoryKey
            chat.promptHistoryKey = key
            chat.promptRecall = PromptRecall()
            if let key, !key.isEmpty, previousKey == nil, !previous.isEmpty {
                chat.promptHistory = previous
            } else if let key, !key.isEmpty {
                chat.promptHistory = bots.first(where: { $0.id == botID }).map {
                    BotStore.loadPromptHistory($0, sessionID: key)
                } ?? []
            } else {
                chat.promptHistory = []
            }
        }
        guard let key, !key.isEmpty, chat.promptHistory.isEmpty else { return }
        let seeded = PromptHistory.seed(from: chat.messages)
        guard !seeded.isEmpty else { return }
        chat.promptHistory = seeded
        if let bot = bots.first(where: { $0.id == botID }) {
            BotStore.savePromptHistory(seeded, sessionID: key, for: bot)
        }
    }

    private func hydrateSessionOwners() {
        for bot in bots {
            for sessionID in BotStore.loadSessionIDs(bot) where sessionOwners[sessionID] == nil {
                sessionOwners[sessionID] = bot.id
            }
        }
    }

    func rememberSession(_ sessionID: String, botID: UUID) {
        guard !sessionID.isEmpty else { return }
        sessionOwners[sessionID] = botID
        if let bot = bots.first(where: { $0.id == botID }) {
            BotStore.rememberSession(sessionID, in: bot)
        }
    }

    func forgetSession(_ sessionID: String, botID: UUID) {
        sessionOwners[sessionID] = nil
        if let bot = bots.first(where: { $0.id == botID }) {
            BotStore.forgetSession(sessionID, in: bot)
            BotStore.forgetPromptHistory(sessionID: sessionID, in: bot)
        }
    }

    private func applyRemoteSessionDeleted(_ data: [String: Any]) {
        guard let sessionID = ChatLogic.eventSessionID(from: data) ?? data["sessionID"] as? String,
              let botID = owner(for: sessionID) else {
            return
        }
        forgetSession(sessionID, botID: botID)
        if currentChat.sendingSessionID == sessionID {
            workingTasks[botID]?.cancel()
        }
        var remaining: [OCSession] = []
        var wasCurrent = false
        mutateChat(botID: botID) { chat in
            wasCurrent = chat.sessionID == sessionID
            chat.sessions.removeAll { $0.id == sessionID }
            remaining = chat.sessions
            if chat.sendingSessionID == sessionID {
                chat.isSending = false
                chat.showWorking = false
                chat.sendingSessionID = nil
            }
            if chat.sessionID == sessionID {
                chat.sessionID = remaining.first?.id
                chat.messages = []
                chat.draftText = ""
                chat.draftTools = []
                chat.pendingForm = nil
            }
        }
        if remaining.isEmpty {
            setPreview("", for: botID)
        }
        if wantsBlankConversation(botID) {
            updatePreview(for: botID)
        } else if wasCurrent, let next = remaining.first {
            selectSession(next)
        } else if remaining.isEmpty, wasCurrent, selectedBotID == botID {
            Task { await startNewConversation() }
        } else {
            updatePreview(for: botID)
        }
        Task { await deleteAutomations(boundTo: [sessionID], botID: botID) }
    }

    private func purgeOpenCodeSessions(ids: [String], directory: String) async {
        guard let client else { return }
        var targets = Set(ids.filter { !$0.isEmpty })
        if !directory.isEmpty {
            let listed = (try? await client.listSessions(directory: directory)) ?? []
            targets.formUnion(listed.map(\.id))
        }
        for sessionID in targets {
            try? await client.deleteSession(sessionID: sessionID)
        }
    }

    private func notifyQuestion(_ form: OCForm) {
        guard let botID = owner(for: form.sessionID) else { return }
        let watching = selectedBotID == botID && chats[botID]?.sessionID == form.sessionID
        guard TaskNotice.shouldAlert(appActive: NSApp.isActive, viewingSession: watching) else { return }
        let botName = bots.first(where: { $0.id == botID })?.name ?? "XBot"
        let body = TaskNotice.body(sessionTitle: nil, preview: form.title, outcome: .waitingForAnswer)
        guard !body.isEmpty else { return }
        TaskNotifier.shared.post(
            title: TaskNotice.title(botName: botName),
            body: body,
            botID: botID,
            sessionID: form.sessionID
        )
    }

    private func notifyTaskFinished(
        botID: UUID,
        sessionID: String,
        botName: String,
        sessionTitle: String?,
        draftPreview: String?,
        outcome: TaskNotice.Outcome
    ) {
        let watching = selectedBotID == botID && chats[botID]?.sessionID == sessionID
        guard TaskNotice.shouldAlert(appActive: NSApp.isActive, viewingSession: watching) else { return }
        let preview = ChatLogic.lastPreview(from: chats[botID]?.messages ?? []) ?? draftPreview
        let body = TaskNotice.body(sessionTitle: sessionTitle, preview: preview, outcome: outcome)
        guard !body.isEmpty else { return }
        TaskNotifier.shared.post(
            title: TaskNotice.title(botName: botName),
            body: body,
            botID: botID,
            sessionID: sessionID
        )
    }

    func owner(for sessionID: String) -> UUID? {
        if let owner = sessionOwners[sessionID] { return owner }
        if currentChat.sessionID == sessionID { return selectedBotID }
        for (botID, chat) in chats {
            if chat.sessionID == sessionID || chat.sendingSessionID == sessionID {
                return botID
            }
        }
        return nil
    }
}
