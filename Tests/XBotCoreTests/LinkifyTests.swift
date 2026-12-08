import Foundation
import XBotCore

enum LinkifyTests {
    static func detectsBareHTTPSLinks() throws {
        let text = "https://jira.qiniu.io/browse/PCDN-25350"
        let matches = Linkify.matches(in: text)
        try expectEqual(matches.count, 1)
        try expectEqual(matches[0].range, NSRange(location: 0, length: (text as NSString).length))
        try expectEqual(matches[0].url.absoluteString, text)
    }

    static func detectsLinkInsideSurroundingText() throws {
        let text = "看这个 https://example.com/path 谢谢"
        let matches = Linkify.matches(in: text)
        try expectEqual(matches.count, 1)
        try expectEqual(matches[0].url.absoluteString, "https://example.com/path")
        let url = (text as NSString).substring(with: matches[0].range)
        try expectEqual(url, "https://example.com/path")
    }

    static func applyAddsLinkAttribute() throws {
        let ns = NSMutableAttributedString(string: "打开 https://opencode.ai 看看")
        try expect(Linkify.apply(to: ns))
        var found: URL?
        ns.enumerateAttribute(Linkify.linkKey, in: NSRange(location: 0, length: ns.length)) { value, _, stop in
            if let url = value as? URL {
                found = url
                stop.pointee = true
            }
        }
        try expectEqual(found, URL(string: "https://opencode.ai"))
    }

    static func applyKeepsExistingMarkdownLink() throws {
        let ns = NSMutableAttributedString(string: "文档 https://example.com")
        let original = URL(string: "https://example.com/docs")!
        ns.addAttribute(Linkify.linkKey, value: original, range: NSRange(location: 0, length: 2))
        try expect(Linkify.apply(to: ns))
        var urls: [URL] = []
        ns.enumerateAttribute(Linkify.linkKey, in: NSRange(location: 0, length: ns.length)) { value, _, _ in
            if let url = value as? URL {
                urls.append(url)
            }
        }
        try expectEqual(urls, [original, URL(string: "https://example.com")!])
    }

    static func applyDoesNotOverwriteExistingURL() throws {
        let text = "https://example.com"
        let ns = NSMutableAttributedString(string: text)
        let original = URL(string: "https://example.com/docs")!
        ns.addAttribute(Linkify.linkKey, value: original, range: NSRange(location: 0, length: (text as NSString).length))
        try expect(Linkify.apply(to: ns))
        var found: URL?
        ns.enumerateAttribute(Linkify.linkKey, in: NSRange(location: 0, length: ns.length)) { value, _, stop in
            if let url = value as? URL {
                found = url
                stop.pointee = true
            }
        }
        try expectEqual(found, original)
    }

    static func skipsEmptyAndNonLinks() throws {
        try expect(Linkify.matches(in: "").isEmpty)
        try expect(Linkify.matches(in: "没有网址，只有文字").isEmpty)
        let ns = NSMutableAttributedString(string: "还没有消息")
        try expect(!Linkify.apply(to: ns))
    }
}
