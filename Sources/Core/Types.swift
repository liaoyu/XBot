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
        guard let raw = updated ?? created else { return nil }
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

    public init(
        id: String,
        type: String,
        text: String? = nil,
        content: [OCContentPart]? = nil,
        files: [OCRawFile]? = nil
    ) {
        self.id = id
        self.type = type
        self.text = text
        self.content = content
        self.files = files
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

    public init(id: String, kind: Kind, attachments: [ChatAttachment] = []) {
        self.id = id
        self.kind = kind
        self.attachments = attachments
    }

    public enum Kind: Equatable {
        case user(String)
        case assistant(text: String, tools: [ToolItem], thinking: String, incomplete: Bool)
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
}

public enum JSONValue {
    public static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    public static func string(_ dict: [String: Any], _ key: String) -> String? {
        dict[key] as? String
    }
}
