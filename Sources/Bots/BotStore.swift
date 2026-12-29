import Foundation
import XBotCore

struct Bot: Identifiable, Equatable {
    var id: UUID
    var name: String
    var symbol: String
    var tint: BotTint
    var createdAt: Date
    var lastActiveAt: Date?
    var preview: String?
    var pinned: Bool = false
    var prefersNewConversation: Bool = false

    var directoryURL: URL {
        BotStore.botsRoot.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    var directoryPath: String {
        directoryURL.resolvingSymlinksInPath().path
    }

    var knowledgeURL: URL {
        directoryURL.appendingPathComponent("knowledge", isDirectory: true)
    }

    var agentsURL: URL {
        directoryURL.appendingPathComponent("AGENTS.md")
    }

    var sessionsURL: URL {
        directoryURL.appendingPathComponent("sessions.json")
    }

    var promptHistoryURL: URL {
        directoryURL.appendingPathComponent("prompt-history.json")
    }
}

extension Bot: Codable {
    enum CodingKeys: String, CodingKey {
        case id, name, symbol, tint, createdAt, lastActiveAt, preview, pinned, prefersNewConversation
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        symbol = try container.decode(String.self, forKey: .symbol)
        tint = try container.decode(BotTint.self, forKey: .tint)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        lastActiveAt = try container.decodeIfPresent(Date.self, forKey: .lastActiveAt)
        preview = try container.decodeIfPresent(String.self, forKey: .preview)
        pinned = try container.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        prefersNewConversation = try container.decodeIfPresent(Bool.self, forKey: .prefersNewConversation) ?? false
    }
}

struct KnowledgeFile: Identifiable, Equatable {
    var id: String { url.path }
    var url: URL
    var name: String { url.lastPathComponent }
}

enum BotStore {
    static let supportRoot: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("app.xbot", isDirectory: true)
    }()

    static var botsRoot: URL {
        supportRoot.appendingPathComponent("bots", isDirectory: true)
    }

    private static var indexURL: URL {
        supportRoot.appendingPathComponent("index.json")
    }

    static func load() -> [Bot] {
        ensureRoots()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard FileManager.default.fileExists(atPath: indexURL.path) else {
            let seed = makeBot(name: "助手", symbol: "sparkles", tint: .cream)
            save([seed])
            return [seed]
        }
        do {
            let data = try Data(contentsOf: indexURL)
            let bots = try decoder.decode([Bot].self, from: data)
            bots.forEach(ensureAgents)
            return bots
        } catch {
            NSLog("XBot: failed to load bot index: \(error.localizedDescription)")
            let seed = makeBot(name: "助手", symbol: "sparkles", tint: .cream)
            save([seed])
            return [seed]
        }
    }

    static func save(_ bots: [Bot]) {
        ensureRoots()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        do {
            let data = try encoder.encode(bots)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            NSLog("XBot: failed to save bot index: \(error.localizedDescription)")
        }
    }

    static func draftBot(name: String, symbol: String = "sparkles", tint: BotTint = .cream) -> Bot {
        Bot(
            id: UUID(),
            name: name,
            symbol: symbol,
            tint: tint,
            createdAt: Date(),
            lastActiveAt: Date()
        )
    }

    static func makeBot(name: String, symbol: String = "sparkles", tint: BotTint = .cream) -> Bot {
        let bot = draftBot(name: name, symbol: symbol, tint: tint)
        writeSkeleton(for: bot, agents: defaultAgents(name: name))
        return bot
    }

    static func writeSkeleton(for bot: Bot, agents: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: bot.knowledgeURL, withIntermediateDirectories: true)
        try? agents.write(to: bot.agentsURL, atomically: true, encoding: .utf8)
        let config = """
        {
          "$schema": "https://opencode.ai/config.json",
          "permission": "allow",
          "instructions": ["knowledge/**/*.md"]
        }
        """
        try? config.write(
            to: bot.directoryURL.appendingPathComponent("opencode.json"),
            atomically: true,
            encoding: .utf8
        )
    }

    static func defaultAgents(name: String) -> String {
        """
        # \(name)

        优先使用本目录 `knowledge/` 中的资料回答。
        资料未覆盖的问题，使用网络搜索或网页读取后再回答。
        不要编造事实；确实查不到时再说明不知道。
        """
    }

    static func loadAgents(_ bot: Bot) -> String {
        (try? String(contentsOf: bot.agentsURL, encoding: .utf8))
            ?? defaultAgents(name: bot.name)
    }

    static func saveAgents(_ text: String, for bot: Bot) {
        try? FileManager.default.createDirectory(at: bot.directoryURL, withIntermediateDirectories: true)
        try? text.write(to: bot.agentsURL, atomically: true, encoding: .utf8)
    }

    static func ensureAgents(_ bot: Bot) {
        guard !FileManager.default.fileExists(atPath: bot.agentsURL.path) else { return }
        saveAgents(defaultAgents(name: bot.name), for: bot)
    }

    static func knowledgeFiles(_ bot: Bot) -> [KnowledgeFile] {
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(
            at: bot.knowledgeURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls
            .filter { ["md", "txt", "markdown"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { KnowledgeFile(url: $0) }
    }

    static func loadKnowledge(_ file: KnowledgeFile) -> String {
        (try? String(contentsOf: file.url, encoding: .utf8)) ?? ""
    }

    static func saveKnowledge(_ file: KnowledgeFile, text: String) {
        try? FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: file.url, atomically: true, encoding: .utf8)
    }

    static func createKnowledge(named rawName: String, in bot: Bot, text: String = "") -> KnowledgeFile {
        try? FileManager.default.createDirectory(at: bot.knowledgeURL, withIntermediateDirectories: true)
        let name = uniqueKnowledgeName(rawName, in: bot)
        let file = KnowledgeFile(url: bot.knowledgeURL.appendingPathComponent(name))
        saveKnowledge(file, text: text)
        return file
    }

    static func renameKnowledge(_ file: KnowledgeFile, to rawName: String, in bot: Bot) -> KnowledgeFile {
        let name = uniqueKnowledgeName(rawName, in: bot, ignoring: file.url)
        let dest = bot.knowledgeURL.appendingPathComponent(name)
        guard dest != file.url else { return file }
        _ = try? FileManager.default.removeItem(at: dest)
        try? FileManager.default.moveItem(at: file.url, to: dest)
        return KnowledgeFile(url: dest)
    }

    static func importKnowledge(urls: [URL], into bot: Bot) {
        let fm = FileManager.default
        try? fm.createDirectory(at: bot.knowledgeURL, withIntermediateDirectories: true)
        for url in urls {
            let dest = bot.knowledgeURL.appendingPathComponent(url.lastPathComponent)
            _ = try? fm.removeItem(at: dest)
            _ = url.startAccessingSecurityScopedResource()
            defer { url.stopAccessingSecurityScopedResource() }
            try? fm.copyItem(at: url, to: dest)
        }
    }

    static func removeKnowledge(_ file: KnowledgeFile) {
        try? FileManager.default.removeItem(at: file.url)
    }

    private static func uniqueKnowledgeName(_ rawName: String, in bot: Bot, ignoring: URL? = nil) -> String {
        var name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = "memory" }
        let ext = (name as NSString).pathExtension.lowercased()
        if !["md", "txt", "markdown"].contains(ext) {
            name += ".md"
        }
        let stem = (name as NSString).deletingPathExtension
        let suffix = (name as NSString).pathExtension
        var candidate = name
        var index = 2
        while FileManager.default.fileExists(atPath: bot.knowledgeURL.appendingPathComponent(candidate).path),
              bot.knowledgeURL.appendingPathComponent(candidate).path != ignoring?.path {
            candidate = "\(stem)-\(index).\(suffix)"
            index += 1
        }
        return candidate
    }

    static func loadSessionIDs(_ bot: Bot) -> [String] {
        guard let data = try? Data(contentsOf: bot.sessionsURL),
              let ids = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return uniqued(ids)
    }

    static func saveSessionIDs(_ ids: [String], for bot: Bot) {
        try? FileManager.default.createDirectory(at: bot.directoryURL, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(uniqued(ids)) else { return }
        try? data.write(to: bot.sessionsURL, options: .atomic)
    }

    static func rememberSession(_ sessionID: String, in bot: Bot) {
        guard !sessionID.isEmpty else { return }
        var ids = loadSessionIDs(bot)
        if ids.first == sessionID { return }
        ids.removeAll { $0 == sessionID }
        ids.insert(sessionID, at: 0)
        saveSessionIDs(ids, for: bot)
    }

    static func forgetSession(_ sessionID: String, in bot: Bot) {
        var ids = loadSessionIDs(bot)
        ids.removeAll { $0 == sessionID }
        saveSessionIDs(ids, for: bot)
    }

    static func loadPromptHistory(_ bot: Bot, sessionID: String) -> [String] {
        guard !sessionID.isEmpty,
              let data = try? Data(contentsOf: bot.promptHistoryURL) else {
            return []
        }
        return PromptHistory.decodeStore(data)[sessionID] ?? []
    }

    static func savePromptHistory(_ entries: [String], sessionID: String, for bot: Bot) {
        guard !sessionID.isEmpty else { return }
        try? FileManager.default.createDirectory(at: bot.directoryURL, withIntermediateDirectories: true)
        var store = (try? Data(contentsOf: bot.promptHistoryURL)).map(PromptHistory.decodeStore) ?? [:]
        let cleaned = PromptHistory.uniqued(entries)
        if cleaned.isEmpty {
            store.removeValue(forKey: sessionID)
        } else {
            store[sessionID] = cleaned
        }
        persistPromptHistory(store, for: bot)
    }

    static func forgetPromptHistory(sessionID: String, in bot: Bot) {
        guard !sessionID.isEmpty,
              let data = try? Data(contentsOf: bot.promptHistoryURL) else {
            return
        }
        var store = PromptHistory.decodeStore(data)
        guard store.removeValue(forKey: sessionID) != nil else { return }
        persistPromptHistory(store, for: bot)
    }

    private static func persistPromptHistory(_ store: [String: [String]], for bot: Bot) {
        if store.isEmpty {
            try? FileManager.default.removeItem(at: bot.promptHistoryURL)
            return
        }
        guard let data = try? JSONEncoder().encode(store) else { return }
        try? data.write(to: bot.promptHistoryURL, options: .atomic)
    }

    private static func uniqued(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for id in ids where !id.isEmpty && seen.insert(id).inserted {
            result.append(id)
            if result.count == 50 { break }
        }
        return result
    }

    static func delete(_ bot: Bot) {
        try? FileManager.default.removeItem(at: bot.directoryURL)
    }

    private static func ensureRoots() {
        try? FileManager.default.createDirectory(at: botsRoot, withIntermediateDirectories: true)
    }
}
