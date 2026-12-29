import Foundation
import XBotCore

enum MessageParsingTests {
    static func parsesUserMessageFromCodable() throws {
        let raw = OCRawMessage(id: "u1", type: "user", text: "hello")
        try expectEqual(MessageParsing.chatItem(from: raw), ChatItem(id: "u1", kind: .user("hello")))
    }

    static func parsesAssistantToolsAndText() throws {
        let raw = OCRawMessage(
            id: "a1",
            type: "assistant",
            content: [
                OCContentPart(type: "text", text: "looking"),
                OCContentPart(
                    type: "tool",
                    id: "t1",
                    name: "read",
                    state: OCToolState(status: "completed", title: "AGENTS.md")
                ),
            ]
        )
        let item = MessageParsing.chatItem(from: raw)
        guard case .assistant(let text, let tools, let thinking, let incomplete) = item?.kind else {
            throw TestFailure(description: "expected assistant")
        }
        try expectEqual(item?.id, "a1")
        try expectEqual(text, "looking")
        try expectEqual(tools, [ToolItem(id: "t1", name: "read", status: "completed", detail: "AGENTS.md")])
        try expectEqual(thinking, "")
        try expect(!incomplete)
    }

    static func decodesMessageListJSON() throws {
        let json = """
        {
          "data": [
            { "id": "u1", "type": "user", "text": "hi" },
            {
              "id": "a1",
              "type": "assistant",
              "content": [
                { "type": "text", "text": "ok" },
                {
                  "type": "tool",
                  "id": "t1",
                  "name": "bash",
                  "state": {
                    "status": "completed",
                    "input": { "command": "ls -la" }
                  }
                }
              ]
            }
          ]
        }
        """.data(using: .utf8)!
        let list = try JSONDecoder().decode(MessageList.self, from: json)
        let items = list.data.compactMap(MessageParsing.chatItem(from:))
        try expectEqual(items.count, 2)
        try expectEqual(items[0], ChatItem(id: "u1", kind: .user("hi")))
        guard case .assistant(let text, let tools, _, _) = items[1].kind else {
            throw TestFailure(description: "expected assistant")
        }
        try expectEqual(text, "ok")
        try expectEqual(tools.first?.detail, "ls -la")
    }

    static func parsesUserFilesFromCodable() throws {
        let raw = OCRawMessage(
            id: "u1",
            type: "user",
            text: "see",
            files: [
                OCRawFile(
                    name: "shot.png",
                    mime: "image/png",
                    source: OCRawFileSource(uri: "file:///tmp/shot.png")
                ),
                OCRawFile(name: "clip.png", mime: "image/png", data: "abcd"),
            ]
        )
        let item = MessageParsing.chatItem(from: raw)
        try expectEqual(item?.id, "u1")
        try expectEqual(item?.attachments.map(\.name), ["shot.png", "clip.png"])
        try expectEqual(item?.attachments[0].uri, "file:///tmp/shot.png")
        try expectEqual(item?.attachments[1].uri, "data:image/png;base64,abcd")
    }

    static func parsesUserFilesFromDictionary() throws {
        let item = MessageParsing.chatItem(from: [
            "id": "u2",
            "type": "user",
            "text": "",
            "files": [
                ["uri": "file:///tmp/a.pdf", "name": "a.pdf"],
            ],
        ])
        try expectEqual(item?.attachments.first?.name, "a.pdf")
        try expectEqual(item?.attachments.first?.uri, "file:///tmp/a.pdf")
        try expectEqual(item?.attachments.first?.mime, "application/pdf")
    }

    static func prefersEmbeddedFileDataOverLocalURI() throws {
        let raw = OCRawMessage(
            id: "u1",
            type: "user",
            text: "see",
            files: [
                OCRawFile(
                    name: "IMG_4641.PNG",
                    mime: "image/jpeg",
                    data: "/9j/4AAQ",
                    source: OCRawFileSource(uri: "file:///Users/django/Downloads/IMG_4641.PNG")
                ),
            ]
        )
        let item = MessageParsing.chatItem(from: raw)
        try expectEqual(item?.attachments.first?.name, "IMG_4641.PNG")
        try expectEqual(item?.attachments.first?.mime, "image/jpeg")
        try expectEqual(item?.attachments.first?.uri, "data:image/jpeg;base64,/9j/4AAQ")
    }

    static func marksAssistantIncompleteWhenToolStillRunning() throws {
        let raw = OCRawMessage(
            id: "a1",
            type: "assistant",
            content: [
                OCContentPart(
                    type: "tool",
                    id: "t1",
                    name: "bash",
                    state: OCToolState(status: "running", title: "ls")
                ),
            ]
        )
        let item = MessageParsing.chatItem(from: raw)
        guard case .assistant(let text, let tools, _, let incomplete) = item?.kind else {
            throw TestFailure(description: "expected assistant")
        }
        try expectEqual(text, "")
        try expectEqual(tools.first?.status, "running")
        try expect(incomplete)
    }

    static func skipsEmptyAssistantAndUnknownTypes() throws {
        try expectNil(MessageParsing.chatItem(from: OCRawMessage(id: "x", type: "system")))
        try expectNil(MessageParsing.chatItem(from: OCRawMessage(id: "a", type: "assistant", content: [])))
    }

    static func parsesCompactionMessage() throws {
        let item = MessageParsing.chatItem(from: OCRawMessage(id: "c1", type: "compaction"))
        try expectEqual(item, ChatItem(id: "c1", kind: .compacted))
    }

    static func parsesCompactionPartOnAssistant() throws {
        let items = MessageParsing.chatItems(from: OCRawMessage(
            id: "a1",
            type: "assistant",
            content: [
                OCContentPart(type: "text", text: "keep going"),
                OCContentPart(type: "compaction", id: "p1"),
            ]
        ))
        try expectEqual(items.count, 2)
        guard case .assistant(let text, _, _, _) = items[0].kind else {
            throw TestFailure(description: "expected assistant")
        }
        try expectEqual(text, "keep going")
        try expectEqual(items[1], ChatItem(id: "a1-compacted", kind: .compacted))
    }

    static func compactionOnlyAssistantBecomesDivider() throws {
        let items = MessageParsing.chatItems(from: OCRawMessage(
            id: "a1",
            type: "assistant",
            content: [OCContentPart(type: "compaction", id: "p1")]
        ))
        try expectEqual(items, [ChatItem(id: "a1-compacted", kind: .compacted)])
    }

    static func decodesNestedInfoPartsCompaction() throws {
        let json = """
        [
          {
            "info": { "id": "u1", "role": "user" },
            "parts": [{ "type": "text", "text": "hi" }]
          },
          {
            "info": { "id": "c1", "type": "compaction" },
            "parts": []
          }
        ]
        """.data(using: .utf8)!
        let items = MessageParsing.chatItems(fromJSON: json)
        try expectEqual(items.count, 2)
        try expectEqual(items[0], ChatItem(id: "u1", kind: .user("hi")))
        try expectEqual(items[1], ChatItem(id: "c1", kind: .compacted))
    }

    static func modelParsingFiltersDisabledAndDeprecated() throws {
        try expectNil(MessageParsing.model(from: [
            "enabled": false,
            "modelID": "m",
            "providerID": "p",
        ]))
        try expectNil(MessageParsing.model(from: [
            "status": "deprecated",
            "modelID": "m",
            "providerID": "p",
        ]))
        try expectNil(MessageParsing.model(from: [
            "type": "embedding",
            "modelID": "m",
            "providerID": "p",
        ]))
        let model = MessageParsing.model(from: [
            "id": "gpt",
            "providerID": "opencode",
            "name": " GPT ",
        ])
        try expectEqual(model, OCModel(providerID: "opencode", modelID: "gpt", name: "GPT"))
        try expectEqual(model?.providerLabel, "OpenCode")
    }

    static func toolDetailPrefersInputOverTitle() throws {
        try expectEqual(
            MessageParsing.toolItem(id: "", name: "read", state: ["title": "open file"]).detail,
            "open file"
        )
        let command = "curl -s https://example.com/very/long/path"
        try expectEqual(
            MessageParsing.toolItem(id: "", name: "bash", state: [
                "title": "short",
                "input": ["command": command],
            ]).detail,
            command
        )
        try expectEqual(
            MessageParsing.toolItem(id: "", name: "grep", state: [
                "input": ["path": "/tmp/a.md", "pattern": "foo"],
            ]).detail,
            "foo /tmp/a.md"
        )
        try expectEqual(MessageParsing.toolItem(id: "", name: "read", state: [:] as [String: Any]).detail, "read")
        try expectEqual(
            MessageParsing.clip("  a   b  " + String(repeating: "x", count: 100)).count,
            80
        )
    }

    static func toolItemKeepsFullInputAndOutput() throws {
        let command = "curl -s " + String(repeating: "https://example.com/", count: 8)
        let tool = MessageParsing.toolItem(
            id: "t1",
            name: "bash",
            state: [
                "status": "completed",
                "title": "short",
                "input": ["command": command],
                "output": "ok\nmore",
            ]
        )
        try expectEqual(tool.detail, MessageParsing.clip(command))
        try expect(tool.detail.count <= 80)
        try expectEqual(tool.input, command)
        try expectEqual(tool.output, "ok\nmore")
    }

    static func parsesMessagePageCursor() throws {
        let json = """
        {
          "data": [
            { "id": "n1", "type": "user", "text": "new" },
            { "id": "o1", "type": "user", "text": "old" }
          ],
          "cursor": { "next": "page-2", "previous": "page-0" }
        }
        """.data(using: .utf8)!
        let page = MessageParsing.messagePage(fromJSON: json)
        try expectEqual(page.rows.count, 2)
        try expectEqual(page.nextCursor, "page-2")
        try expectEqual(MessageParsing.messageID(from: page.rows[0]), "n1")
    }

    static func mergesUniqueNewestFirstPages() throws {
        let first: [[String: Any]] = [
            ["id": "n1", "type": "user", "text": "newest"],
            ["id": "m1", "type": "user", "text": "middle"],
        ]
        let second: [[String: Any]] = [
            ["id": "m1", "type": "user", "text": "dup"],
            ["id": "o1", "type": "user", "text": "oldest"],
        ]
        let merged = MessageParsing.appendingUniqueNewestFirst(first, page: second)
        try expectEqual(merged.added, 1)
        try expectEqual(merged.rows.map { MessageParsing.messageID(from: $0) }, ["n1", "m1", "o1"])
        let items = MessageParsing.chronologicalChatItems(fromNewestFirst: merged.rows)
        try expectEqual(items, [
            ChatItem(id: "o1", kind: .user("oldest")),
            ChatItem(id: "m1", kind: .user("middle")),
            ChatItem(id: "n1", kind: .user("newest")),
        ])
    }

    static func nestedInfoRowsKeepCursorAndID() throws {
        let json = """
        {
          "data": [
            {
              "info": { "id": "u1", "role": "user" },
              "parts": [{ "type": "text", "text": "hi" }]
            }
          ],
          "cursor": { "next": "" }
        }
        """.data(using: .utf8)!
        let page = MessageParsing.messagePage(fromJSON: json)
        try expectEqual(page.nextCursor, nil)
        try expectEqual(MessageParsing.messageID(from: page.rows[0]), "u1")
        try expectEqual(
            MessageParsing.chronologicalChatItems(fromNewestFirst: page.rows),
            [ChatItem(id: "u1", kind: .user("hi"))]
        )
    }

    static func parsesNestedMessageTime() throws {
        let json = """
        {
          "data": [
            {
              "info": {
                "id": "u1",
                "role": "user",
                "time": { "created": 1735372800, "updated": 1735376400 }
              },
              "parts": [{ "type": "text", "text": "hi" }]
            }
          ]
        }
        """.data(using: .utf8)!
        let items = MessageParsing.chatItems(fromJSON: json)
        try expectEqual(items.count, 1)
        try expectEqual(items[0].id, "u1")
        try expectEqual(items[0].sentAt, Date(timeIntervalSince1970: 1_735_372_800))
    }

    static func parsesCodableMessageTime() throws {
        let raw = OCRawMessage(
            id: "a1",
            type: "assistant",
            content: [OCContentPart(type: "text", text: "ok")],
            time: OCSessionTime(created: 1_735_372_800, updated: 1_735_373_000)
        )
        let item = MessageParsing.chatItem(from: raw)
        try expectEqual(item?.sentAt, Date(timeIntervalSince1970: 1_735_372_800))
    }
}
