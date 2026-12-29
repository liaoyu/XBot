import Foundation
import XBotCore

actor OpenCodeClient {
    private var endpoint: OpenCodeEndpoint
    private let session: URLSession

    init(endpoint: OpenCodeEndpoint) {
        self.endpoint = endpoint
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.httpAdditionalHeaders = [
            "Authorization": endpoint.basicAuthHeader,
            "Accept": "application/json"
        ]
        self.session = URLSession(configuration: config)
    }

    func info() async throws -> ServerInfo {
        try await get("api/info")
    }

    func listActiveSessions() async throws -> Set<String> {
        let data = try await rawGet("api/session/active")
        let root = JSONValue.object(data) ?? [:]
        let rows = root["data"] as? [String: Any] ?? [:]
        return Set(rows.keys)
    }

    func listSessions(directory: String) async throws -> [OCSession] {
        let list: SessionList = try await get(
            "api/session",
            query: [
                "directory": directory,
                "limit": "50",
                "order": "desc"
            ]
        )
        return list.data
    }

    func getSession(sessionID: String) async throws -> OCSession {
        let data = try await rawGet("api/session/\(sessionID)")
        if let envelope = try? JSONDecoder().decode(Envelope<OCSession>.self, from: data) {
            return envelope.data
        }
        return try JSONDecoder().decode(OCSession.self, from: data)
    }

    func appendingKnownSessions(
        _ list: [OCSession],
        knownIDs: [String]
    ) async -> (sessions: [OCSession], missing: [String]) {
        var sessions = list
        let listed = Set(list.map(\.id))
        var missing: [String] = []
        for sessionID in knownIDs where !listed.contains(sessionID) {
            do {
                sessions.append(try await getSession(sessionID: sessionID))
            } catch let error as OpenCodeError where error.isNotFound {
                missing.append(sessionID)
            } catch {
                continue
            }
        }
        return (sessions, missing)
    }

    func createSession(directory: String, title: String?, model: OCModel?) async throws -> OCSession {
        var body: [String: Any] = [
            "location": ["directory": directory]
        ]
        if let title, !title.isEmpty {
            body["title"] = title
        }
        if let model {
            body["model"] = model.ref
        }
        let envelope: Envelope<OCSession> = try await post("api/session", body: body)
        return envelope.data
    }

    func listModels() async throws -> [OCModel] {
        let data = try await rawGet("api/model")
        let root = JSONValue.object(data) ?? [:]
        let rows = root["data"] as? [[String: Any]] ?? []
        return rows.compactMap(MessageParsing.model(from:))
    }

    func switchModel(sessionID: String, model: OCModel) async throws {
        try await postEmpty(
            "api/session/\(sessionID)/model",
            body: ["model": model.ref]
        )
    }

    func prompt(sessionID: String, text: String, files: [ChatAttachment] = []) async throws {
        var body: [String: Any] = ["text": text]
        if !files.isEmpty {
            body["files"] = files.map { file -> [String: Any] in
                var item: [String: Any] = ["uri": file.uri]
                if !file.name.isEmpty {
                    item["name"] = file.name
                }
                return item
            }
        }
        try await postEmpty(
            "api/session/\(sessionID)/prompt",
            body: body
        )
    }

    func interrupt(sessionID: String) async throws {
        try await postEmpty("api/session/\(sessionID)/interrupt")
    }

    func deleteSession(sessionID: String) async throws {
        do {
            try await sendEmpty("api/session/\(sessionID)", method: "DELETE")
        } catch let error as OpenCodeError where error.isNotFound {
            return
        }
    }

    func updateSessionTitle(sessionID: String, title: String) async throws {
        try await sendEmpty(
            "api/session/\(sessionID)",
            method: "PATCH",
            body: ["title": title]
        )
    }

    func messages(sessionID: String) async throws -> [ChatItem] {
        var rows: [[String: Any]] = []
        var cursor: String?
        var pages = 0
        while pages < 40 {
            pages += 1
            var query: [String: String] = [:]
            if let cursor, !cursor.isEmpty {
                query["cursor"] = cursor
            }
            let data = try await rawGet("api/session/\(sessionID)/message", query: query)
            let page = MessageParsing.messagePage(fromJSON: data)
            let merged = MessageParsing.appendingUniqueNewestFirst(rows, page: page.rows)
            rows = merged.rows
            guard merged.added > 0, let next = page.nextCursor, !next.isEmpty, next != cursor else {
                break
            }
            cursor = next
        }
        return MessageParsing.chronologicalChatItems(fromNewestFirst: rows)
    }

    func replyPermission(sessionID: String, requestID: String, decision: String = "always") async throws {
        try await postEmpty(
            "api/session/\(sessionID)/permission/\(requestID)/reply",
            body: ["decision": decision]
        )
    }

    func listForms(sessionID: String) async throws -> [OCForm] {
        let data = try await rawGet("api/session/\(sessionID)/form")
        let root = JSONValue.object(data) ?? [:]
        let rows = root["data"] as? [[String: Any]] ?? []
        return rows.compactMap(FormParsing.form(from:))
    }

    func replyForm(sessionID: String, formID: String, answer: [String: Any]) async throws {
        try await postEmpty(
            "api/session/\(sessionID)/form/\(formID)/reply",
            body: ["answer": answer]
        )
    }

    func cancelForm(sessionID: String, formID: String) async throws {
        try await sendEmpty("api/session/\(sessionID)/form/\(formID)", method: "DELETE")
    }

    func listAutomations(directory: String) async throws -> [OCAutomation] {
        let data = try await rawGet("api/experimental/automation", query: ["directory": directory])
        return AutomationLogic.automations(fromJSON: data)
    }

    func createAutomation(_ body: [String: Any]) async throws -> OCAutomation {
        let data = try await rawSend("api/experimental/automation", method: "POST", body: body)
        let root = JSONValue.object(data) ?? [:]
        let raw = (root["data"] as? [String: Any]) ?? root
        guard let automation = AutomationLogic.automation(from: raw) else {
            throw OpenCodeError(message: "无法解析定时任务")
        }
        return automation
    }

    func pauseAutomation(id: String) async throws {
        try await postEmpty("api/experimental/automation/\(id)/pause")
    }

    func resumeAutomation(id: String) async throws {
        try await postEmpty("api/experimental/automation/\(id)/resume")
    }

    func runAutomation(id: String) async throws {
        try await postEmpty("api/experimental/automation/\(id)/run")
    }

    func updateAutomation(id: String, _ body: [String: Any]) async throws -> OCAutomation {
        let data = try await rawSend("api/experimental/automation/\(id)", method: "PATCH", body: body)
        let root = JSONValue.object(data) ?? [:]
        let raw = (root["data"] as? [String: Any]) ?? root
        guard let automation = AutomationLogic.automation(from: raw) else {
            throw OpenCodeError(message: "无法解析定时任务")
        }
        return automation
    }

    func deleteAutomation(id: String) async throws {
        do {
            try await sendEmpty("api/experimental/automation/\(id)", method: "DELETE")
        } catch let error as OpenCodeError where error.isNotFound {
            return
        }
    }

    private func makeURL(_ path: String, query: [String: String] = [:]) throws -> URL {
        var components = URLComponents(url: endpoint.url.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else {
            throw OpenCodeError(message: "无效请求")
        }
        return url
    }

    private func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        var request = URLRequest(url: try makeURL(path, query: query))
        request.setValue(endpoint.basicAuthHeader, forHTTPHeaderField: "Authorization")
        return try await send(request)
    }

    private func rawGet(_ path: String, query: [String: String] = [:]) async throws -> Data {
        var request = URLRequest(url: try makeURL(path, query: query))
        request.setValue(endpoint.basicAuthHeader, forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw Self.httpError(from: data, response: response)
        }
        return data
    }

    private func post<T: Decodable>(_ path: String, body: [String: Any]) async throws -> T {
        var request = URLRequest(url: endpoint.url.appending(path: path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(endpoint.basicAuthHeader, forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        return try await send(request)
    }

    private func postEmpty(_ path: String, body: [String: Any]? = nil) async throws {
        try await sendEmpty(path, method: "POST", body: body)
    }

    private func rawSend(_ path: String, method: String, body: [String: Any]? = nil) async throws -> Data {
        var request = URLRequest(url: try makeURL(path))
        request.httpMethod = method
        request.setValue(endpoint.basicAuthHeader, forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw Self.httpError(from: data, response: response)
        }
        return data
    }

    private func sendEmpty(_ path: String, method: String, body: [String: Any]? = nil) async throws {
        var request = URLRequest(url: try makeURL(path))
        request.httpMethod = method
        request.setValue(endpoint.basicAuthHeader, forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw Self.httpError(from: data, response: response)
        }
    }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OpenCodeError(message: "无响应")
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw Self.httpError(from: data, response: response)
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw OpenCodeError(message: "无法解析 OpenCode 响应")
        }
    }

    private static func httpError(from data: Data, response: URLResponse) -> OpenCodeError {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if let object = JSONValue.object(data),
           let message = JSONValue.string(object, "message")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !message.isEmpty {
            return OpenCodeError(message: message, statusCode: code)
        }
        let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !text.isEmpty {
            return OpenCodeError(message: "OpenCode HTTP \(code) \(text.prefix(160))", statusCode: code)
        }
        return OpenCodeError(message: "OpenCode HTTP \(code)", statusCode: code)
    }
}
