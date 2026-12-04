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
}
