import Foundation

public struct CodeToken: Equatable {
    public var text: String
    public var kind: Kind

    public init(text: String, kind: Kind) {
        self.text = text
        self.kind = kind
    }

    public enum Kind: Equatable {
        case plain
        case keyword
        case string
        case comment
        case number
        case type
        case punct
    }
}

public enum CodeHighlight {
    /// Layout runs highlighting on the main thread. Past this budget the rest stays plain.
    public static let maxHighlightedUTF8Bytes = 48_000

    public static func tokens(language: String, source: String) -> [CodeToken] {
        guard !source.isEmpty else { return [] }
        return Lexer(language: normalize(language), source: source).tokens()
    }

    private static func normalize(_ language: String) -> String {
        switch language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "js", "javascript", "jsx", "mjs", "cjs": return "js"
        case "ts", "typescript", "tsx": return "ts"
        case "py", "python": return "python"
        case "sh", "bash", "zsh", "shell": return "shell"
        case "yml": return "yaml"
        case "c++", "cc", "cxx", "hpp", "h": return "cpp"
        case "objc", "objective-c": return "objc"
        case "golang": return "go"
        case "kt": return "kotlin"
        case "rb": return "ruby"
        case "md", "markdown": return "markdown"
        default: return language.lowercased()
        }
    }
}

private struct Lexer {
    let language: String
    let bytes: [UInt8]
    private let keywords: Set<String>
    private let lineComment: [UInt8]?
    private let blockOpen: [UInt8]?
    private let blockClose: [UInt8]?
    private let hashComment: Bool
    private let sqlComment: Bool
    private let capitalizeTypes: Bool
    private let pythonQuotes: Bool

    init(language: String, source: String) {
        self.language = language
        self.bytes = Array(source.utf8)
        self.keywords = Self.keywords(for: language)
        switch language {
        case "python", "shell", "yaml", "ruby":
            lineComment = nil
            blockOpen = language == "python" ? Array("\"\"\"".utf8) : nil
            blockClose = blockOpen
            hashComment = true
            sqlComment = false
            capitalizeTypes = false
            pythonQuotes = language == "python"
        case "sql":
            lineComment = nil
            blockOpen = Array("/*".utf8)
            blockClose = Array("*/".utf8)
            hashComment = false
            sqlComment = true
            capitalizeTypes = false
            pythonQuotes = false
        case "html", "xml":
            lineComment = nil
            blockOpen = Array("<!--".utf8)
            blockClose = Array("-->".utf8)
            hashComment = false
            sqlComment = false
            capitalizeTypes = false
            pythonQuotes = false
        case "css":
            lineComment = nil
            blockOpen = Array("/*".utf8)
            blockClose = Array("*/".utf8)
            hashComment = false
            sqlComment = false
            capitalizeTypes = false
            pythonQuotes = false
        default:
            lineComment = Array("//".utf8)
            blockOpen = Array("/*".utf8)
            blockClose = Array("*/".utf8)
            hashComment = false
            sqlComment = false
            capitalizeTypes = ["swift", "ts", "js", "go", "kotlin", "java", "cpp", "c", "objc", "rust"].contains(language)
            pythonQuotes = false
        }
    }

    func tokens() -> [CodeToken] {
        let end = highlightEnd()
        var out: [CodeToken] = []
        out.reserveCapacity(min(max(end / 4, 8), 8_192))
        var i = 0
        var runStart = 0
        var runEnd = 0
        var runKind: CodeToken.Kind?

        func emit(_ start: Int, _ stop: Int, _ kind: CodeToken.Kind) {
            guard start < stop else { return }
            if runKind == kind, runEnd == start {
                runEnd = stop
                return
            }
            if let current = runKind, runStart < runEnd {
                out.append(CodeToken(text: decode(runStart, runEnd), kind: current))
            }
            runStart = start
            runEnd = stop
            runKind = kind
        }

        func finish() {
            if let current = runKind, runStart < runEnd {
                out.append(CodeToken(text: decode(runStart, runEnd), kind: current))
            }
        }

        while i < end {
            let b = bytes[i]
            if isASCIIWhitespace(b) {
                let start = i
                i += 1
                while i < end, isASCIIWhitespace(bytes[i]) { i += 1 }
                emit(start, i, .plain)
                continue
            }
            if let token = consumeComment(from: &i, end: end) {
                emit(token.start, token.end, token.kind)
                continue
            }
            if let token = consumeString(from: &i, end: end) {
                emit(token.start, token.end, token.kind)
                continue
            }
            if isASCIIDigit(b) || (b == 0x2E && i + 1 < end && isASCIIDigit(bytes[i + 1])) {
                let start = i
                consumeNumber(from: &i, end: end)
                emit(start, i, .number)
                continue
            }
            if isIdentStart(b) {
                let start = i
                i += utf8Length(at: i, end: end)
                while i < end, isIdentContinue(bytes[i]) {
                    i += utf8Length(at: i, end: end)
                }
                let word = decode(start, i)
                if keywords.contains(word) {
                    emit(start, i, .keyword)
                } else if capitalizeTypes, word.first?.isUppercase == true {
                    emit(start, i, .type)
                } else {
                    emit(start, i, .plain)
                }
                continue
            }
            let start = i
            i += utf8Length(at: i, end: end)
            emit(start, i, .punct)
        }
        if end < bytes.count {
            emit(end, bytes.count, .plain)
        }
        finish()
        return out
    }

    private func highlightEnd() -> Int {
        let limit = min(bytes.count, CodeHighlight.maxHighlightedUTF8Bytes)
        guard limit < bytes.count else { return bytes.count }
        var end = limit
        while end > 0, bytes[end] & 0xC0 == 0x80 {
            end -= 1
        }
        return end
    }

    private func consumeComment(from i: inout Int, end: Int) -> (start: Int, end: Int, kind: CodeToken.Kind)? {
        if let marker = lineComment, hasPrefix(marker, at: i, end: end) {
            let start = i
            consumeUntilNewline(from: &i, end: end)
            return (start, i, .comment)
        }
        if hashComment, bytes[i] == 0x23 {
            let start = i
            consumeUntilNewline(from: &i, end: end)
            return (start, i, .comment)
        }
        if sqlComment, hasPrefix(Self.dashDash, at: i, end: end) {
            let start = i
            consumeUntilNewline(from: &i, end: end)
            return (start, i, .comment)
        }
        if let open = blockOpen, let close = blockClose, hasPrefix(open, at: i, end: end) {
            let start = i
            i += open.count
            let kind: CodeToken.Kind = pythonQuotes && open == Self.tripleQuote ? .string : .comment
            consumeDelimited(closer: close, from: &i, end: end)
            return (start, i, kind)
        }
        return nil
    }

    private func consumeString(from i: inout Int, end: Int) -> (start: Int, end: Int, kind: CodeToken.Kind)? {
        let quote = bytes[i]
        guard quote == 0x22 || quote == 0x27 || quote == 0x60 else { return nil }
        if pythonQuotes {
            if hasPrefix(Self.tripleQuote, at: i, end: end) {
                let start = i
                i += 3
                consumeDelimited(closer: Self.tripleQuote, from: &i, end: end)
                return (start, i, .string)
            }
            if hasPrefix(Self.tripleSingle, at: i, end: end) {
                let start = i
                i += 3
                consumeDelimited(closer: Self.tripleSingle, from: &i, end: end)
                return (start, i, .string)
            }
        }
        let start = i
        i += 1
        while i < end {
            let current = bytes[i]
            if current == 0x5C {
                i += 1
                if i < end { i += utf8Length(at: i, end: end) }
                continue
            }
            if current == quote {
                i += 1
                break
            }
            if quote != 0x60, current == 0x0A || current == 0x0D { break }
            i += utf8Length(at: i, end: end)
        }
        return (start, i, .string)
    }

    private func consumeNumber(from i: inout Int, end: Int) {
        if bytes[i] == 0x30, i + 1 < end, isRadixPrefix(bytes[i + 1]) {
            i += 2
        }
        while i < end {
            let b = bytes[i]
            if isASCIIHexDigit(b) || b == 0x2E || b == 0x5F || b == 0x65 || b == 0x45 {
                i += 1
                continue
            }
            if b == 0x2B || b == 0x2D {
                guard i > 0, bytes[i - 1] == 0x65 || bytes[i - 1] == 0x45 else { break }
                i += 1
                continue
            }
            break
        }
    }

    private func consumeUntilNewline(from i: inout Int, end: Int) {
        while i < end, bytes[i] != 0x0A, bytes[i] != 0x0D {
            i += utf8Length(at: i, end: end)
        }
    }

    private func consumeDelimited(closer: [UInt8], from i: inout Int, end: Int) {
        while i < end, !hasPrefix(closer, at: i, end: end) {
            i += utf8Length(at: i, end: end)
        }
        if hasPrefix(closer, at: i, end: end) {
            i += closer.count
        }
    }

    private func hasPrefix(_ marker: [UInt8], at index: Int, end: Int) -> Bool {
        guard index + marker.count <= end else { return false }
        for offset in marker.indices {
            if bytes[index + offset] != marker[offset] { return false }
        }
        return true
    }

    private func utf8Length(at index: Int, end: Int) -> Int {
        let b = bytes[index]
        let need: Int
        if b < 0x80 { need = 1 }
        else if b & 0xE0 == 0xC0 { need = 2 }
        else if b & 0xF0 == 0xE0 { need = 3 }
        else if b & 0xF8 == 0xF0 { need = 4 }
        else { need = 1 }
        return min(need, end - index)
    }

    private func decode(_ start: Int, _ end: Int) -> String {
        String(decoding: bytes[start..<end], as: UTF8.self)
    }

    private func isIdentStart(_ b: UInt8) -> Bool {
        isASCIILetter(b) || b == 0x5F || b == 0x24 || b >= 0x80
    }

    private func isIdentContinue(_ b: UInt8) -> Bool {
        isASCIILetter(b) || isASCIIDigit(b) || b == 0x5F || b == 0x24 || b >= 0x80
    }

    private func isASCIIWhitespace(_ b: UInt8) -> Bool {
        b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C
    }

    private func isASCIILetter(_ b: UInt8) -> Bool {
        (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
    }

    private func isASCIIDigit(_ b: UInt8) -> Bool {
        b >= 0x30 && b <= 0x39
    }

    private func isASCIIHexDigit(_ b: UInt8) -> Bool {
        isASCIIDigit(b) || (b >= 0x41 && b <= 0x46) || (b >= 0x61 && b <= 0x66)
    }

    private func isRadixPrefix(_ b: UInt8) -> Bool {
        b == 0x78 || b == 0x58 || b == 0x62 || b == 0x42 || b == 0x6F || b == 0x4F
    }

    private static let dashDash: [UInt8] = [0x2D, 0x2D]
    private static let tripleQuote: [UInt8] = [0x22, 0x22, 0x22]
    private static let tripleSingle: [UInt8] = [0x27, 0x27, 0x27]

    private static func keywords(for language: String) -> Set<String> {
        switch language {
        case "js", "ts":
            return [
                "break", "case", "catch", "class", "const", "continue", "debugger", "default", "delete",
                "do", "else", "export", "extends", "false", "finally", "for", "function", "if", "import",
                "in", "instanceof", "let", "new", "null", "return", "super", "switch", "this", "throw",
                "true", "try", "typeof", "undefined", "var", "void", "while", "with", "yield", "async",
                "await", "of", "from", "as", "static", "get", "set", "constructor", "type", "interface",
                "implements", "enum", "public", "private", "protected", "readonly", "infer", "keyof",
                "never", "unknown", "any", "boolean", "number", "string", "symbol", "namespace",
            ]
        case "swift":
            return [
                "associatedtype", "class", "deinit", "enum", "extension", "fileprivate", "func", "import",
                "init", "inout", "internal", "let", "open", "operator", "private", "precedencegroup",
                "protocol", "public", "rethrows", "static", "struct", "subscript", "typealias", "var",
                "break", "case", "catch", "continue", "default", "defer", "do", "else", "fallthrough",
                "for", "guard", "if", "in", "repeat", "return", "throw", "switch", "where", "while",
                "as", "Any", "false", "is", "nil", "self", "Self", "super", "true", "try", "throws",
                "async", "await", "some", "actor", "isolated", "nonisolated",
            ]
        case "python":
            return [
                "False", "None", "True", "and", "as", "assert", "async", "await", "break", "class",
                "continue", "def", "del", "elif", "else", "except", "finally", "for", "from", "global",
                "if", "import", "in", "is", "lambda", "nonlocal", "not", "or", "pass", "raise", "return",
                "try", "while", "with", "yield",
            ]
        case "go":
            return [
                "break", "case", "chan", "const", "continue", "default", "defer", "else", "fallthrough",
                "for", "func", "go", "goto", "if", "import", "interface", "map", "package", "range",
                "return", "select", "struct", "switch", "type", "var", "true", "false", "nil", "iota",
            ]
        case "json":
            return ["true", "false", "null"]
        case "shell":
            return [
                "if", "then", "else", "elif", "fi", "for", "while", "do", "done", "case", "esac", "in",
                "function", "return", "exit", "export", "local", "readonly", "select", "until", "time",
            ]
        case "sql":
            return [
                "SELECT", "FROM", "WHERE", "AND", "OR", "NOT", "INSERT", "INTO", "VALUES", "UPDATE",
                "SET", "DELETE", "CREATE", "TABLE", "INDEX", "JOIN", "LEFT", "RIGHT", "INNER", "ON",
                "AS", "IN", "IS", "NULL", "ORDER", "BY", "GROUP", "HAVING", "LIMIT", "OFFSET", "TRUE",
                "FALSE", "select", "from", "where", "and", "or", "not", "insert", "into", "values",
                "update", "set", "delete", "create", "table", "join", "left", "right", "inner", "on",
                "as", "in", "is", "null", "order", "by", "group", "having", "limit",
            ]
        case "rust":
            return [
                "as", "async", "await", "break", "const", "continue", "crate", "dyn", "else", "enum",
                "extern", "false", "fn", "for", "if", "impl", "in", "let", "loop", "match", "mod",
                "move", "mut", "pub", "ref", "return", "self", "Self", "static", "struct", "super",
                "trait", "true", "type", "unsafe", "use", "where", "while",
            ]
        case "java", "kotlin":
            return [
                "abstract", "as", "break", "case", "catch", "class", "const", "continue", "default",
                "do", "else", "enum", "false", "final", "finally", "for", "fun", "if", "import", "in",
                "interface", "is", "new", "null", "object", "override", "package", "private", "protected",
                "public", "return", "static", "super", "this", "throw", "true", "try", "typealias",
                "val", "var", "void", "when", "while",
            ]
        case "cpp", "c", "objc":
            return [
                "auto", "break", "case", "char", "const", "continue", "default", "do", "double", "else",
                "enum", "extern", "float", "for", "goto", "if", "inline", "int", "long", "register",
                "return", "short", "signed", "sizeof", "static", "struct", "switch", "typedef", "union",
                "unsigned", "void", "volatile", "while", "bool", "true", "false", "class", "namespace",
                "template", "typename", "using", "virtual", "public", "private", "protected", "nil",
                "YES", "NO", "self", "super", "id",
            ]
        case "css":
            return [
                "important", "from", "to", "and", "or", "not", "only", "screen", "media", "supports",
            ]
        default:
            return [
                "if", "else", "for", "while", "return", "true", "false", "null", "nil", "func", "function",
                "class", "const", "let", "var", "import", "export",
            ]
        }
    }
}
