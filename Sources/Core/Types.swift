import Foundation

public struct OpenCodeEndpoint: Equatable {
    public var url: URL
    public var username: String
    public var password: String

    public init(url: URL, username: String, password: String) {
        self.url = url
        self.username = username
        self.password = password
    }
}

public struct ServerInfo: Decodable {
    public var version: String?

    public init(version: String? = nil) {
        self.version = version
    }
}

public struct OCModel: Identifiable, Equatable, Hashable, Codable {
    public var providerID: String
    public var modelID: String
    public var name: String

    public var id: String { "\(providerID)/\(modelID)" }

    public var providerLabel: String {
        switch providerID {
        case "opencode": return "OpenCode"
        case "fenno": return "Fenno"
        case "deepseek": return "DeepSeek"
        default: return providerID
        }
    }

    public var ref: [String: String] {
        ["id": modelID, "providerID": providerID]
    }

    public init(providerID: String, modelID: String, name: String) {
        self.providerID = providerID
        self.modelID = modelID
        self.name = name
    }
}

public struct OCSession: Decodable, Identifiable, Equatable {
    public var id: String
    public var title: String?
    public var location: OCLocation?
    public var time: OCSessionTime?

    public var updatedAt: Date? { time?.date }

    public init(id: String, title: String? = nil, location: OCLocation? = nil, time: OCSessionTime? = nil) {
        self.id = id
        self.title = title
        self.location = location
        self.time = time
    }
}

public struct OCSessionTime: Equatable {
    public var created: Double?
    public var updated: Double?

    public var date: Date? {
        Self.decodeDate(updated ?? created)
    }

    public var createdDate: Date? {
        Self.decodeDate(created ?? updated)
    }

    private static func decodeDate(_ raw: Double?) -> Date? {
        guard let raw else { return nil }
        let seconds = raw > 10_000_000_000 ? raw / 1000 : raw
        return Date(timeIntervalSince1970: seconds)
    }

    public init(created: Double? = nil, updated: Double? = nil) {
        self.created = created
        self.updated = updated
    }
}

extension OCSessionTime: Decodable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        created = Self.number(from: container, key: .created)
        updated = Self.number(from: container, key: .updated)
    }

    private enum CodingKeys: String, CodingKey {
        case created, updated
    }

    private static func number(from container: KeyedDecodingContainer<CodingKeys>, key: CodingKeys) -> Double? {
        if let value = try? container.decode(Double.self, forKey: key) { return value }
        if let value = try? container.decode(Int64.self, forKey: key) { return Double(value) }
        return nil
    }
}

public struct OCLocation: Decodable, Equatable {
    public var directory: String?

    public init(directory: String? = nil) {
        self.directory = directory
    }
}

public struct Envelope<T: Decodable>: Decodable {
    public var data: T
}

public struct SessionList: Decodable {
    public var data: [OCSession]
}

public struct MessageList: Decodable {
    public var data: [OCRawMessage]
}

public struct OCRawMessage: Decodable, Identifiable, Equatable {
    public var id: String
    public var type: String
    public var text: String?
    public var content: [OCContentPart]?
    public var files: [OCRawFile]?
    public var time: OCSessionTime?

    public init(
        id: String,
        type: String,
        text: String? = nil,
        content: [OCContentPart]? = nil,
        files: [OCRawFile]? = nil,
        time: OCSessionTime? = nil
    ) {
        self.id = id
        self.type = type
        self.text = text
        self.content = content
        self.files = files
        self.time = time
    }
}

public struct OCRawFile: Decodable, Equatable {
    public var name: String?
    public var mime: String?
    public var data: String?
    public var uri: String?
    public var source: OCRawFileSource?

    public init(
        name: String? = nil,
        mime: String? = nil,
        data: String? = nil,
        uri: String? = nil,
        source: OCRawFileSource? = nil
    ) {
        self.name = name
        self.mime = mime
        self.data = data
        self.uri = uri
        self.source = source
    }
}

public struct OCRawFileSource: Decodable, Equatable {
    public var uri: String?

    public init(uri: String? = nil) {
        self.uri = uri
    }
}

public struct OCContentPart: Decodable, Identifiable, Equatable {
    public var type: String
    public var text: String?
    public var id: String?
    public var name: String?
    public var state: OCToolState?

    public var stableID: String { id ?? "\(type)-\(name ?? text ?? "")" }

    public init(
        type: String,
        text: String? = nil,
        id: String? = nil,
        name: String? = nil,
        state: OCToolState? = nil
    ) {
        self.type = type
        self.text = text
        self.id = id
        self.name = name
        self.state = state
    }
}

public struct OCToolState: Decodable, Equatable {
    public var status: String?
    public var title: String?
    public var output: String?
    public var input: OCToolInput?

    public init(
        status: String? = nil,
        title: String? = nil,
        output: String? = nil,
        input: OCToolInput? = nil
    ) {
        self.status = status
        self.title = title
        self.output = output
        self.input = input
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        output = try container.decodeIfPresent(String.self, forKey: .output)
        input = try? container.decodeIfPresent(OCToolInput.self, forKey: .input)
    }

    private enum CodingKeys: String, CodingKey {
        case status, title, output, input
    }
}

public struct OCToolInput: Decodable, Equatable {
    public var command: String?
    public var description: String?
    public var path: String?
    public var pattern: String?

    public init(
        command: String? = nil,
        description: String? = nil,
        path: String? = nil,
        pattern: String? = nil
    ) {
        self.command = command
        self.description = description
        self.path = path
        self.pattern = pattern
    }
}

public struct ChatAttachment: Identifiable, Equatable {
    public var id: String
    public var name: String
    public var mime: String
    public var uri: String

    public var isImage: Bool { mime.lowercased().hasPrefix("image/") }

    public init(id: String = UUID().uuidString, name: String, mime: String, uri: String) {
        self.id = id
        self.name = name
        self.mime = mime
        self.uri = uri
    }
}

public struct ChatItem: Identifiable, Equatable {
    public var id: String
    public var kind: Kind
    public var attachments: [ChatAttachment]
    public var sentAt: Date?

    public init(id: String, kind: Kind, attachments: [ChatAttachment] = [], sentAt: Date? = nil) {
        self.id = id
        self.kind = kind
        self.attachments = attachments
        self.sentAt = sentAt
    }

    public enum Kind: Equatable {
        case user(String)
        case assistant(text: String, tools: [ToolItem], thinking: String, incomplete: Bool)
        case compacted
    }
}

public struct OCForm: Identifiable, Equatable {
    public var id: String
    public var sessionID: String
    public var title: String
    public var fields: [OCFormField]

    public init(id: String, sessionID: String, title: String, fields: [OCFormField]) {
        self.id = id
        self.sessionID = sessionID
        self.title = title
        self.fields = fields
    }
}

public struct OCFormField: Identifiable, Equatable {
    public var key: String
    public var type: String
    public var title: String
    public var description: String
    public var required: Bool
    public var hidden: Bool
    public var placeholder: String
    public var options: [OCFormOption]
    public var custom: Bool
    public var minItems: Int
    public var maxItems: Int?
    public var defaultString: String?
    public var defaultStrings: [String]
    public var defaultBool: Bool?

    public var id: String { key }

    public var isMultiselect: Bool { type == "multiselect" }
    public var isBoolean: Bool { type == "boolean" }
    public var isChoice: Bool { !options.isEmpty && !isMultiselect && !isBoolean }

    public init(
        key: String,
        type: String = "string",
        title: String = "",
        description: String = "",
        required: Bool = false,
        hidden: Bool = false,
        placeholder: String = "",
        options: [OCFormOption] = [],
        custom: Bool = false,
        minItems: Int = 0,
        maxItems: Int? = nil,
        defaultString: String? = nil,
        defaultStrings: [String] = [],
        defaultBool: Bool? = nil
    ) {
        self.key = key
        self.type = type
        self.title = title
        self.description = description
        self.required = required
        self.hidden = hidden
        self.placeholder = placeholder
        self.options = options
        self.custom = custom
        self.minItems = minItems
        self.maxItems = maxItems
        self.defaultString = defaultString
        self.defaultStrings = defaultStrings
        self.defaultBool = defaultBool
    }
}

public struct OCFormOption: Identifiable, Equatable {
    public var value: String
    public var label: String
    public var description: String

    public var id: String { value }

    public init(value: String, label: String, description: String = "") {
        self.value = value
        self.label = label
        self.description = description
    }
}

public struct FormDraft: Equatable {
    public var choice: [String: String]
    public var custom: [String: String]
    public var flags: [String: Bool]
    public var multi: [String: [String]]
    public var text: [String: String]

    public init(
        choice: [String: String] = [:],
        custom: [String: String] = [:],
        flags: [String: Bool] = [:],
        multi: [String: [String]] = [:],
        text: [String: String] = [:]
    ) {
        self.choice = choice
        self.custom = custom
        self.flags = flags
        self.multi = multi
        self.text = text
    }
}

public struct ToolItem: Identifiable, Equatable {
    public var id: String
    public var name: String
    public var status: String
    public var detail: String
    public var input: String
    public var output: String

    public init(
        id: String,
        name: String,
        status: String,
        detail: String = "",
        input: String = "",
        output: String = ""
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.detail = detail
        self.input = input
        self.output = output
    }
}

public enum ConnectionState: Equatable {
    case idle
    case connecting
    case ready(version: String)
    case missingOpenCode
    case failed(String)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    public var isConnecting: Bool {
        switch self {
        case .idle, .connecting: return true
        default: return false
        }
    }
}

public struct OpenCodeError: LocalizedError {
    public var message: String
    public var statusCode: Int?
    public var errorDescription: String? { message }

    public init(message: String, statusCode: Int? = nil) {
        self.message = message
        self.statusCode = statusCode
    }

    public var isNotFound: Bool { statusCode == 404 }
    public var isForbidden: Bool { statusCode == 403 }
}

public struct MessagePage {
    public var rows: [[String: Any]]
    public var nextCursor: String?

    public init(rows: [[String: Any]] = [], nextCursor: String? = nil) {
        self.rows = rows
        self.nextCursor = nextCursor
    }
}

public enum JSONValue {
    public static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    public static func string(_ dict: [String: Any], _ key: String) -> String? {
        dict[key] as? String
    }

    public static func number(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? Int { return Double(value) }
        if let value = value as? Int64 { return Double(value) }
        if let value = value as? NSNumber { return value.doubleValue }
        return nil
    }

    public static func date(_ value: Any?) -> Date? {
        guard let raw = number(value) else { return nil }
        let seconds = raw > 10_000_000_000 ? raw / 1000 : raw
        return Date(timeIntervalSince1970: seconds)
    }
}

public struct OCAutomation: Identifiable, Equatable {
    public var id: String
    public var name: String
    public var sessionID: String?
    public var directory: String
    public var status: OCAutomationStatus
    public var trigger: OCAutomationTrigger
    public var action: OCAutomationAction
    public var tz: String
    public var runCount: Int
    public var nextDueAt: Date?
    public var lastRunAt: Date?
    public var lastOutcome: OCAutomationOutcome?
    public var lastOutput: String?
    public var running: Bool
    public var expiresAt: Date?

    public init(
        id: String,
        name: String,
        sessionID: String? = nil,
        directory: String,
        status: OCAutomationStatus,
        trigger: OCAutomationTrigger,
        action: OCAutomationAction,
        tz: String = "",
        runCount: Int = 0,
        nextDueAt: Date? = nil,
        lastRunAt: Date? = nil,
        lastOutcome: OCAutomationOutcome? = nil,
        lastOutput: String? = nil,
        running: Bool = false,
        expiresAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.sessionID = sessionID
        self.directory = directory
        self.status = status
        self.trigger = trigger
        self.action = action
        self.tz = tz
        self.runCount = runCount
        self.nextDueAt = nextDueAt
        self.lastRunAt = lastRunAt
        self.lastOutcome = lastOutcome
        self.lastOutput = lastOutput
        self.running = running
        self.expiresAt = expiresAt
    }
}

public enum OCAutomationStatus: String, Equatable {
    case active
    case paused
    case done
}

public enum OCAutomationOutcome: String, Equatable {
    case fired
    case late
    case skipped
    case disabled
    case failed
    case expired
}

public enum OCAutomationTrigger: Equatable {
    case at(String)
    case every(String)
    case cron(String)
    case event(server: String, name: String)
}

public enum OCAutomationAction: Equatable {
    case prompt(String, sessionID: String?)
    case code(String)
    case shell(String)
}

public struct AutomationDraft: Equatable {
    public var name = ""
    public var prompt = ""
    public var schedule: AutomationSchedule = .once
    public var at = Date().addingTimeInterval(3600)
    public var hour = 9
    public var minute = 0
    public var everyAmount = 1
    public var everyUnit: AutomationEveryUnit = .hours
    public var cron = "0 9 * * 1-5"
    public var bindCurrentSession = false

    public init() {}
}

public enum AutomationSchedule: String, CaseIterable, Identifiable, Equatable {
    case once
    case daily
    case weekdays
    case every
    case cron

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .once: return "一次"
        case .daily: return "每天"
        case .weekdays: return "工作日"
        case .every: return "每隔"
        case .cron: return "Cron"
        }
    }
}

public enum AutomationEveryUnit: String, CaseIterable, Identifiable, Equatable {
    case minutes
    case hours
    case days

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .minutes: return "分钟"
        case .hours: return "小时"
        case .days: return "天"
        }
    }
}
