import Foundation

public enum Linkify {
    public struct Match: Equatable {
        public var range: NSRange
        public var url: URL

        public init(range: NSRange, url: URL) {
            self.range = range
            self.url = url
        }
    }

    /// AppKit's `.link` key; keep Core on Foundation only.
    public static let linkKey = NSAttributedString.Key("NSLink")

    private static let detector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue
    )

    public static func matches(in text: String) -> [Match] {
        guard !text.isEmpty, let detector else { return [] }
        let full = NSRange(location: 0, length: (text as NSString).length)
        return detector.matches(in: text, options: [], range: full).compactMap { result in
            guard let url = result.url, result.range.length > 0 else { return nil }
            return Match(range: result.range, url: url)
        }
    }

    @discardableResult
    public static func apply(to string: NSMutableAttributedString) -> Bool {
        var found = false
        for match in matches(in: string.string) {
            guard match.range.location >= 0,
                  NSMaxRange(match.range) <= string.length else { continue }
            if alreadyLinked(string, range: match.range) {
                found = true
                continue
            }
            if isCode(string, range: match.range) { continue }
            string.addAttribute(linkKey, value: match.url, range: match.range)
            found = true
        }
        return found
    }

    private static func alreadyLinked(_ string: NSAttributedString, range: NSRange) -> Bool {
        var linked = false
        string.enumerateAttribute(linkKey, in: range) { value, _, stop in
            if value != nil {
                linked = true
                stop.pointee = true
            }
        }
        return linked
    }

    private static func isCode(_ string: NSAttributedString, range: NSRange) -> Bool {
        var code = false
        string.enumerateAttribute(.inlinePresentationIntent, in: range) { value, _, stop in
            if let intent = value as? InlinePresentationIntent, intent.contains(.code) {
                code = true
                stop.pointee = true
            }
        }
        return code
    }
}
