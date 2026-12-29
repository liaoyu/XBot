import Foundation
import XBotCore

extension AppStore {
    func refreshAutomations() async {
        guard let botID = selectedBotID else { return }
        await refreshAutomations(for: botID)
    }

    func refreshAutomations(for botID: UUID) async {
        guard let client, connection.isReady else { return }
        guard let bot = bots.first(where: { $0.id == botID }) else { return }
        if botID == selectedBotID {
            isLoadingAutomations = true
        }
        defer {
            if botID == selectedBotID {
                isLoadingAutomations = false
            }
        }
        do {
            let listed = try await client.listAutomations(directory: bot.directoryPath)
            let mine = AutomationLogic.sorted(
                listed.filter { AutomationLogic.belongs($0, toDirectory: bot.directoryPath) }
            )
            automations[botID] = mine
            if botID == selectedBotID {
                automationError = nil
            }
        } catch let error as OpenCodeError where error.isForbidden || error.isNotFound {
            automations[botID] = []
            if botID == selectedBotID {
                automationError = "本机 OpenCode 未开启定时任务"
            }
        } catch {
            if botID == selectedBotID {
                automationError = error.localizedDescription
            }
        }
    }

    func createAutomation(_ draft: AutomationDraft) async {
        guard let client, let bot = selectedBot else { return }
        errorMessage = nil
        automationError = nil
        let title = ChatLogic.clipPreview(draft.name.isEmpty ? draft.prompt : draft.name)
        let sessionID: String
        do {
            if draft.bindCurrentSession {
                sessionID = try await ensureSession(client: client, bot: bot, title: title)
            } else {
                sessionID = try await createAutomationSession(client: client, bot: bot, title: title)
            }
        } catch {
            automationError = error.localizedDescription
            return
        }
        guard let body = AutomationLogic.createPayload(
            draft,
            directory: bot.directoryPath,
            sessionID: sessionID
        ) else {
            automationError = "请填写任务内容"
            if !draft.bindCurrentSession {
                await discardAutomationSession(sessionID, botID: bot.id)
            }
            return
        }
        do {
            let created = try await client.createAutomation(body)
            adoptAutomation(created, botID: bot.id)
            showNotice("已添加定时任务")
        } catch let error as OpenCodeError where error.isForbidden {
            automationError = "本机 OpenCode 未开启定时任务"
            if !draft.bindCurrentSession {
                await discardAutomationSession(sessionID, botID: bot.id)
            }
        } catch {
            automationError = error.localizedDescription
            if !draft.bindCurrentSession {
                await discardAutomationSession(sessionID, botID: bot.id)
            }
        }
    }

    func updateAutomation(_ item: OCAutomation, draft: AutomationDraft) async {
        guard let client else { return }
        errorMessage = nil
        automationError = nil
        let sessionID: String?
        if draft.bindCurrentSession, let bot = selectedBot {
            do {
                sessionID = try await ensureSession(
                    client: client,
                    bot: bot,
                    title: ChatLogic.clipPreview(draft.name.isEmpty ? draft.prompt : draft.name)
                )
            } catch {
                automationError = error.localizedDescription
                return
            }
        } else {
            sessionID = AutomationLogic.boundSessionID(item)
        }
        guard let body = AutomationLogic.updatePayload(draft, keepingSession: sessionID) else {
            automationError = "请填写任务内容"
            return
        }
        do {
            let updated = try await client.updateAutomation(id: item.id, body)
            if let botID = owner(of: updated) ?? owner(of: item) ?? selectedBotID {
                adoptAutomation(updated, botID: botID)
            }
            showNotice("已保存定时任务")
        } catch let error as OpenCodeError where error.isForbidden {
            automationError = "本机 OpenCode 未开启定时任务"
        } catch {
            automationError = error.localizedDescription
        }
    }

    func pauseAutomation(_ item: OCAutomation) async {
        await mutateAutomation(item) { client, id in
            try await client.pauseAutomation(id: id)
        }
    }

    func resumeAutomation(_ item: OCAutomation) async {
        await mutateAutomation(item) { client, id in
            try await client.resumeAutomation(id: id)
        }
    }

    func runAutomation(_ item: OCAutomation) async {
        await mutateAutomation(item) { client, id in
            try await client.runAutomation(id: id)
        }
    }

    func deleteAutomation(_ item: OCAutomation) async {
        guard let client else { return }
        do {
            try await client.deleteAutomation(id: item.id)
            if let botID = owner(of: item) {
                automations[botID] = (automations[botID] ?? []).filter { $0.id != item.id }
            }
        } catch {
            automationError = error.localizedDescription
        }
    }

    func handleAutomationEvent(type: String, data: [String: Any]) -> Bool {
        guard type.hasPrefix("automation") || type.contains(".automation") else { return false }
        if let sessionID = ChatLogic.eventSessionID(from: data) ?? data["sessionID"] as? String,
           let botID = owner(for: sessionID) {
            Task { await refreshAutomations(for: botID) }
            return true
        }
        if let directory = ChatLogic.eventDirectory(from: data),
           let botID = owner(forDirectory: directory) {
            Task { await refreshAutomations(for: botID) }
            return true
        }
        Task { await refreshKnownAutomations() }
        return true
    }

    func purgeAutomations(directory: String) async {
        guard let client else { return }
        let listed = (try? await client.listAutomations(directory: directory)) ?? []
        for item in listed where AutomationLogic.belongs(item, toDirectory: directory) {
            try? await client.deleteAutomation(id: item.id)
        }
    }

    func deleteAutomations(boundTo sessionIDs: Set<String>, botID: UUID) async {
        guard !sessionIDs.isEmpty else { return }
        let listed = automations[botID] ?? []
        let doomed = AutomationLogic.automations(listed, boundTo: sessionIDs)
        guard !doomed.isEmpty else { return }
        for item in doomed {
            try? await client?.deleteAutomation(id: item.id)
        }
        automations[botID] = (automations[botID] ?? []).filter { item in
            !sessionIDs.contains { AutomationLogic.isBound(item, toSession: $0) }
        }
    }

    private func refreshKnownAutomations() async {
        let botIDs = Set(automations.keys).union(selectedBotID.map { [$0] } ?? [])
        guard !botIDs.isEmpty else {
            await refreshAutomations()
            return
        }
        for botID in botIDs {
            await refreshAutomations(for: botID)
        }
    }

    private func discardAutomationSession(_ sessionID: String, botID: UUID) async {
        try? await client?.deleteSession(sessionID: sessionID)
        forgetSession(sessionID, botID: botID)
        mutateChat(botID: botID) { chat in
            chat.sessions.removeAll { $0.id == sessionID }
            if chat.sessionID == sessionID {
                chat.sessionID = chat.sessions.first?.id
            }
        }
    }

    private func mutateAutomation(
        _ item: OCAutomation,
        _ body: (OpenCodeClient, String) async throws -> Void
    ) async {
        guard let client else { return }
        do {
            try await body(client, item.id)
            if let botID = owner(of: item) {
                await refreshAutomations(for: botID)
            } else {
                await refreshAutomations()
            }
        } catch {
            automationError = error.localizedDescription
        }
    }

    private func adoptAutomation(_ item: OCAutomation, botID: UUID) {
        var next = automations[botID] ?? []
        next.removeAll { $0.id == item.id }
        next.insert(item, at: 0)
        automations[botID] = AutomationLogic.sorted(next)
        if let sessionID = item.sessionID {
            rememberSession(sessionID, botID: botID)
        }
        if case .prompt(_, let sessionID) = item.action, let sessionID {
            rememberSession(sessionID, botID: botID)
        }
    }

    private func owner(of item: OCAutomation) -> UUID? {
        if let sessionID = item.sessionID, let botID = owner(for: sessionID) {
            return botID
        }
        return owner(forDirectory: item.directory)
    }

    func owner(forDirectory directory: String) -> UUID? {
        let trimmed = directory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let resolved = URL(fileURLWithPath: trimmed).resolvingSymlinksInPath().path
        return bots.first { bot in
            URL(fileURLWithPath: bot.directoryPath).resolvingSymlinksInPath().path == resolved
        }?.id
    }
}
