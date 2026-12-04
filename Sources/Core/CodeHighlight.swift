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
    let source: String
    private let keywords: Set<String>
    private let lineComment: String?
    private let blockComment: (String, String)?
    private let hashComment: Bool
    private let sqlComment: Bool
    private let capitalizeTypes: Bool

    init(language: String, source: String) {
        self.language = language
        self.source = source
        self.keywords = Self.keywords(for: language)
        switch language {
        case "python", "shell", "yaml", "ruby":
            lineComment = nil
            blockComment = language == "python" ? ("\"\"\"", "\"\"\"") : nil
            hashComment = true
            sqlComment = false
            capitalizeTypes = false
        case "sql":
            lineComment = nil
            blockComment = ("/*", "*/")
            hashComment = false
            sqlComment = true
            capitalizeTypes = false
        case "html", "xml":
            lineComment = nil
            blockComment = ("<!--", "-->")
            hashComment = false
            sqlComment = false
            capitalizeTypes = false
        case "css":
            lineComment = nil
            blockComment = ("/*", "*/")
            hashComment = false
            sqlComment = false
            capitalizeTypes = false
        default:
            lineComment = "//"
            blockComment = ("/*", "*/")
            hashComment = false
            sqlComment = false
            capitalizeTypes = ["swift", "ts", "js", "go", "kotlin", "java", "cpp", "c", "objc", "rust"].contains(language)
        }
    }

    func tokens() -> [CodeToken] {
        var out: [CodeToken] = []
        var i = source.startIndex
        while i < source.endIndex {
            let ch = source[i]
            if ch.isNewline || ch.isWhitespace {
                let start = i
                i = source.index(after: i)
                while i < source.endIndex, source[i].isWhitespace || source[i].isNewline {
                    i = source.index(after: i)
                }
                out.append(CodeToken(text: String(source[start..<i]), kind: .plain))
                continue
            }
            if let token = consumeComment(from: &i) {
                out.append(token)
                continue
            }
            if let token = consumeString(from: &i) {
                out.append(token)
                continue
            }
            if ch.isNumber || (ch == "." && peek(after: i)?.isNumber == true) {
                out.append(consumeNumber(from: &i))
                continue
            }
            if isIdentStart(ch) {
                out.append(consumeIdent(from: &i))
                continue
            }
            out.append(CodeToken(text: String(ch), kind: .punct))
            i = source.index(after: i)
        }
        return mergePlain(out)
    }

    private func consumeComment(from i: inout String.Index) -> CodeToken? {
        if let marker = lineComment, hasPrefix(marker, at: i) {
            return consume(untilNewlineFrom: &i, kind: .comment)
        }
        if hashComment, source[i] == "#" {
            return consume(untilNewlineFrom: &i, kind: .comment)
        }
        if sqlComment, hasPrefix("--", at: i) {
            return consume(untilNewlineFrom: &i, kind: .comment)
        }
        if let block = blockComment, hasPrefix(block.0, at: i) {
            let start = i
            i = source.index(i, offsetBy: block.0.count, limitedBy: source.endIndex) ?? source.endIndex
            if language == "python", block.0 == "\"\"\"" {
                return consumeDelimited(from: start, closer: "\"\"\"", i: &i, kind: .string)
            }
            return consumeDelimited(from: start, closer: block.1, i: &i, kind: .comment)
        }
        return nil
    }

    private func consumeString(from i: inout String.Index) -> CodeToken? {
        let ch = source[i]
        if ch == "\"" || ch == "'" || ch == "`" {
            if language == "python", hasPrefix("\"\"\"", at: i) || hasPrefix("'''", at: i) {
                let quote = hasPrefix("\"\"\"", at: i) ? "\"\"\"" : "'''"
                let start = i
                i = source.index(i, offsetBy: quote.count, limitedBy: source.endIndex) ?? source.endIndex
                return consumeDelimited(from: start, closer: quote, i: &i, kind: .string)
            }
            let start = i
            i = source.index(after: i)
            while i < source.endIndex {
                let current = source[i]
                if current == "\\" {
                    i = source.index(after: i)
                    if i < source.endIndex { i = source.index(after: i) }
                    continue
                }
                if current == ch {
                    i = source.index(after: i)
                    break
                }
                if current.isNewline, ch != "`" { break }
                i = source.index(after: i)
            }
            return CodeToken(text: String(source[start..<i]), kind: .string)
        }
        return nil
    }

    private func consumeNumber(from i: inout String.Index) -> CodeToken {
        let start = i
        if source[i] == "0", let next = peek(after: i), "xXbBoO".contains(next) {
            i = source.index(after: i)
            i = source.index(after: i)
        }
        while i < source.endIndex {
            let ch = source[i]
            if ch.isHexDigit || ch == "." || ch == "_" || ch == "e" || ch == "E" || ch == "+" || ch == "-" {
                if (ch == "+" || ch == "-"), let prev = peek(before: i), prev != "e", prev != "E" { break }
                i = source.index(after: i)
                continue
            }
            break
        }
        return CodeToken(text: String(source[start..<i]), kind: .number)
    }

    private func consumeIdent(from i: inout String.Index) -> CodeToken {
        let start = i
        i = source.index(after: i)
        while i < source.endIndex, isIdent(source[i]) {
            i = source.index(after: i)
        }
        let word = String(source[start..<i])
        if keywords.contains(word) {
            return CodeToken(text: word, kind: .keyword)
        }
        if capitalizeTypes, word.first?.isUppercase == true {
            return CodeToken(text: word, kind: .type)
        }
        return CodeToken(text: word, kind: .plain)
    }

    private func consume(untilNewlineFrom i: inout String.Index, kind: CodeToken.Kind) -> CodeToken {
        let start = i
        while i < source.endIndex, !source[i].isNewline {
            i = source.index(after: i)
        }
        return CodeToken(text: String(source[start..<i]), kind: kind)
    }

    private func consumeDelimited(from start: String.Index, closer: String, i: inout String.Index, kind: CodeToken.Kind) -> CodeToken {
        while i < source.endIndex, !hasPrefix(closer, at: i) {
            i = source.index(after: i)
        }
        if hasPrefix(closer, at: i) {
            i = source.index(i, offsetBy: closer.count, limitedBy: source.endIndex) ?? source.endIndex
        }
        return CodeToken(text: String(source[start..<i]), kind: kind)
    }

    private func hasPrefix(_ value: String, at index: String.Index) -> Bool {
        source[index...].hasPrefix(value)
    }

    private func peek(after index: String.Index) -> Character? {
        let next = source.index(after: index)
        return next < source.endIndex ? source[next] : nil
    }

    private func peek(before index: String.Index) -> Character? {
        guard index > source.startIndex else { return nil }
        return source[source.index(before: index)]
    }

    private func isIdentStart(_ ch: Character) -> Bool {
        ch.isLetter || ch == "_" || ch == "$"
    }

    private func isIdent(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber || ch == "_" || ch == "$"
    }

    private func mergePlain(_ tokens: [CodeToken]) -> [CodeToken] {
        guard !tokens.isEmpty else { return tokens }
        var merged: [CodeToken] = []
        for token in tokens {
            if token.kind == .plain, let last = merged.last, last.kind == .plain {
                merged[merged.count - 1].text += token.text
            } else {
                merged.append(token)
            }
        }
        return merged
    }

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
