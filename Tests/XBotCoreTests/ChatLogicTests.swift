import Foundation
import XBotCore

enum ChatLogicTests {
    static func collapseKeepsUserMessages() throws {
        let items = [
            ChatItem(id: "u1", kind: .user("hi")),
            ChatItem(id: "a1", kind: .assistant(text: "hello", tools: [], thinking: "", incomplete: false)),
        ]
        try expectEqual(ChatLogic.collapseExecutions(items), items)
    }

    static func collapseFoldsToolStepsThenKeepsAnswer() throws {
        let items = [
            ChatItem(id: "u1", kind: .user("go")),
            ChatItem(
                id: "t1",
                kind: .assistant(
                    text: "looking",
                    tools: [ToolItem(id: "tool-1", name: "read", status: "completed", detail: "file.md")],
                    thinking: "",
                    incomplete: false
                )
            ),
            ChatItem(
                id: "t2",
                kind: .assistant(
                    text: "",
                    tools: [ToolItem(id: "tool-2", name: "grep", status: "completed", detail: "pattern")],
                    thinking: "",
                    incomplete: false
                )
            ),
            ChatItem(id: "a1", kind: .assistant(text: "done", tools: [], thinking: "", incomplete: false)),
        ]
        let collapsed = ChatLogic.collapseExecutions(items)
        try expectEqual(collapsed.count, 3)
        try expectEqual(collapsed[0].id, "u1")
        guard case .assistant(let text, let tools, let thinking, let incomplete) = collapsed[1].kind else {
            throw TestFailure(description: "expected folded assistant")
        }
        try expectEqual(collapsed[1].id, "t1")
        try expectEqual(text, "")
        try expectEqual(tools.map(\.id), ["tool-1", "tool-2"])
        try expectEqual(thinking, "looking")
        try expect(!incomplete)
        guard case .assistant(let answer, let answerTools, _, _) = collapsed[2].kind else {
            throw TestFailure(description: "expected answer")
        }
        try expectEqual(answer, "done")
        try expect(answerTools.isEmpty)
    }

    static func collapsePromotesLastThoughtWhenNoAnswer() throws {
        let items = [
            ChatItem(
                id: "t1",
                kind: .assistant(
                    text: "step one",
                    tools: [ToolItem(id: "tool-1", name: "read", status: "completed")],
                    thinking: "",
                    incomplete: false
                )
            ),
            ChatItem(
                id: "t2",
                kind: .assistant(
                    text: "final note",
                    tools: [ToolItem(id: "tool-2", name: "write", status: "completed")],
                    thinking: "",
                    incomplete: false
                )
            ),
        ]
        let collapsed = ChatLogic.collapseExecutions(items)
        try expectEqual(collapsed.count, 1)
        guard case .assistant(let text, let tools, let thinking, _) = collapsed[0].kind else {
            throw TestFailure(description: "expected folded assistant")
        }
        try expectEqual(text, "final note")
        try expectEqual(tools.count, 2)
        try expectEqual(thinking, "step one")
    }

    static func visibleMessagesAppendsDraftWhileSending() throws {
        let chat = BotChat(
            messages: [ChatItem(id: "u1", kind: .user("hi"))],
            draftText: "partial",
            isSending: true
        )
        let visible = ChatLogic.visibleMessages(from: chat)
        try expectEqual(visible.count, 2)
        try expectEqual(visible[1].id, "draft")
    }

    static func visibleMessagesKeepsStreamingDraftOutOfHistoryFold() throws {
        let chat = BotChat(
            messages: [
                ChatItem(id: "u1", kind: .user("go")),
                ChatItem(
                    id: "a1",
                    kind: .assistant(
                        text: "done",
                        tools: [ToolItem(id: "old", name: "read", status: "completed")],
                        thinking: "",
                        incomplete: false
                    )
                ),
            ],
            draftText: "streaming",
            draftTools: [ToolItem(id: "new", name: "grep", status: "running")],
            isSending: true
        )
        let visible = ChatLogic.visibleMessages(from: chat)
        try expectEqual(visible.count, 3)
        try expectEqual(visible[2].id, "draft")
        guard case .assistant(let text, let tools, let thinking, let incomplete) = visible[2].kind else {
            throw TestFailure(description: "expected streaming draft")
        }
        try expectEqual(text, "streaming")
        try expectEqual(tools.map(\.id), ["new"])
        try expectEqual(thinking, "")
        try expect(incomplete)
    }

    static func eventSessionFieldsReadNestedPayloads() throws {
        try expectEqual(ChatLogic.eventSessionID(from: ["sessionID": "s1"]), "s1")
        try expectEqual(ChatLogic.eventSessionID(from: ["session": ["id": "s2", "title": "Hello"]]), "s2")
        try expectEqual(ChatLogic.eventSessionID(from: ["form": ["id": "frm_1", "sessionID": "s4"]]), "s4")
        try expectEqual(ChatLogic.eventSessionTitle(from: ["title": "  Named  "]), "Named")
        try expectEqual(ChatLogic.eventSessionTitle(from: ["info": ["id": "s3", "title": "From info"]]), "From info")
        try expectNil(ChatLogic.eventSessionTitle(from: ["title": "   "]))
        try expectEqual(ChatLogic.eventFormID(from: ["id": "frm_1", "sessionID": "s4"]), "frm_1")
        try expectEqual(ChatLogic.eventFormID(from: ["form": ["id": "frm_2", "sessionID": "s5"]]), "frm_2")
        try expectNil(ChatLogic.eventFormID(from: ["id": "ses_1"]))
    }

    static func renamingUpdatesMatchingSessionTitle() throws {
        let sessions = [
            OCSession(id: "a", title: "old"),
            OCSession(id: "b", title: "keep"),
        ]
        let next = ChatLogic.renaming(sessions, id: "a", title: "新对话标题")
        try expectEqual(next[0].title, "新对话标题")
        try expectEqual(next[1].title, "keep")
    }

    static func placeholderTitlesAreNotShown() throws {
        try expect(ChatLogic.isPlaceholderTitle(nil))
        try expect(ChatLogic.isPlaceholderTitle(""))
        try expect(ChatLogic.isPlaceholderTitle("新对话"))
        try expect(ChatLogic.isPlaceholderTitle("New session"))
        try expect(!ChatLogic.isPlaceholderTitle("修标题"))
        try expectEqual(ChatLogic.displayTitle(for: OCSession(id: "s", title: "新对话")), "未命名对话")
        try expectEqual(ChatLogic.displayTitle(for: OCSession(id: "s", title: "修标题")), "修标题")
    }

    static func adoptingTitleOnlyFillsPlaceholders() throws {
        let sessions = [
            OCSession(id: "a", title: "新对话"),
            OCSession(id: "b", title: "already named"),
        ]
        let next = ChatLogic.adoptingTitle(sessions, id: "a", proposed: "  hello   world  ")
        try expectEqual(next[0].title, "hello world")
        let kept = ChatLogic.adoptingTitle(next, id: "b", proposed: "should not win")
        try expectEqual(kept[1].title, "already named")
    }

    static func mergingTitlesKeepsBetterLocalName() throws {
        let existing = [OCSession(id: "a", title: "hello world")]
        let incoming = [OCSession(id: "a", title: "新对话"), OCSession(id: "b", title: "other")]
        let merged = ChatLogic.mergingTitles(incoming: incoming, existing: existing)
        try expectEqual(merged[0].title, "hello world")
        try expectEqual(merged[1].title, "other")
    }

    static func sessionBelongsComparesResolvedPaths() throws {
        let session = OCSession(id: "s1", location: OCLocation(directory: "/tmp/bot-a"))
        try expect(ChatLogic.sessionBelongs(session, toDirectory: "/tmp/bot-a"))
        try expect(!ChatLogic.sessionBelongs(session, toDirectory: "/tmp/bot-b"))
        try expect(!ChatLogic.sessionBelongs(OCSession(id: "s2"), toDirectory: "/tmp/bot-a"))
    }

    static func latestSessionPrefersMatchingDirectory() throws {
        let list = [
            OCSession(id: "other", location: OCLocation(directory: "/tmp/bot-b")),
            OCSession(id: "mine", location: OCLocation(directory: "/tmp/bot-a")),
        ]
        try expectEqual(ChatLogic.latestSession(in: list, botPath: "/tmp/bot-a")?.id, "mine")
        try expectNil(ChatLogic.latestSession(in: list, botPath: "/tmp/missing"))
    }

    static func latestSessionFallsBackWhenNoDirectories() throws {
        let list = [OCSession(id: "first"), OCSession(id: "second")]
        try expectEqual(ChatLogic.latestSession(in: list, botPath: "/tmp/bot-a")?.id, "first")
    }

    static func sessionsKeepsMatchingDirectoryEntries() throws {
        let list = [
            OCSession(id: "a1", location: OCLocation(directory: "/tmp/bot-a")),
            OCSession(id: "b1", location: OCLocation(directory: "/tmp/bot-b")),
            OCSession(id: "a2", location: OCLocation(directory: "/tmp/bot-a")),
        ]
        try expectEqual(ChatLogic.sessions(in: list, botPath: "/tmp/bot-a").map(\.id), ["a1", "a2"])
    }

    static func sessionsKeepsKnownIDsAfterMove() throws {
        let list = [
            OCSession(id: "other", location: OCLocation(directory: "/tmp/bot-b")),
            OCSession(id: "mine", location: OCLocation(directory: "/tmp/bot-a")),
            OCSession(id: "moved", location: OCLocation(directory: "/tmp/downloads/project")),
        ]
        try expectEqual(
            ChatLogic.sessions(in: list, botPath: "/tmp/bot-a", knownIDs: ["moved"]).map(\.id),
            ["moved", "mine"]
        )
        try expectEqual(
            ChatLogic.latestSession(in: list, botPath: "/tmp/bot-a", knownIDs: ["moved"])?.id,
            "moved"
        )
        try expect(ChatLogic.sessionBelongs(list[2], toDirectory: "/tmp/bot-a", knownIDs: ["moved"]))
        try expect(!ChatLogic.sessionBelongs(list[2], toDirectory: "/tmp/bot-a"))
    }

    static func latestSessionPrefersKnownIDOverDirectoryOrder() throws {
        let list = [
            OCSession(id: "mine", location: OCLocation(directory: "/tmp/bot-a")),
            OCSession(id: "moved", location: OCLocation(directory: "/tmp/downloads/project")),
        ]
        try expectEqual(
            ChatLogic.latestSession(in: list, botPath: "/tmp/bot-a", knownIDs: ["moved", "mine"])?.id,
            "moved"
        )
    }

    static func latestSessionSkipsKnownIDsMissingFromList() throws {
        let list = [
            OCSession(id: "mine", location: OCLocation(directory: "/tmp/bot-a")),
        ]
        try expectEqual(
            ChatLogic.latestSession(in: list, botPath: "/tmp/bot-a", knownIDs: ["gone", "mine"])?.id,
            "mine"
        )
    }

    static func clipPreviewCollapsesWhitespace() throws {
        try expectEqual(ChatLogic.clipPreview("  hello   world  "), "hello world")
        try expectEqual(ChatLogic.clipPreview(String(repeating: "a", count: 80)).count, 48)
        try expectEqual(ChatLogic.clipPreview("   "), "")
    }

    static func plainTextPrefersAssistantAnswer() throws {
        let user = ChatItem(id: "u", kind: .user("ask"))
        let assistant = ChatItem(
            id: "a",
            kind: .assistant(text: "answer", tools: [], thinking: "thought", incomplete: false)
        )
        let thinkingOnly = ChatItem(
            id: "t",
            kind: .assistant(text: "", tools: [], thinking: "thought", incomplete: false)
        )
        try expectEqual(ChatLogic.plainText(user), "ask")
        try expectEqual(ChatLogic.plainText(assistant), "answer")
        try expectEqual(ChatLogic.plainText(thinkingOnly), "thought")
        try expectEqual(ChatLogic.plainText(ChatItem(id: "c", kind: .compacted)), "")
    }

    static func collapseStopsAtCompactedDivider() throws {
        let items = [
            ChatItem(
                id: "t1",
                kind: .assistant(
                    text: "looking",
                    tools: [ToolItem(id: "tool-1", name: "read", status: "completed")],
                    thinking: "",
                    incomplete: false
                )
            ),
            ChatItem(id: "c1", kind: .compacted),
            ChatItem(id: "a1", kind: .assistant(text: "after", tools: [], thinking: "", incomplete: false)),
        ]
        let collapsed = ChatLogic.collapseExecutions(items)
        try expectEqual(collapsed.count, 3)
        try expectEqual(collapsed[1], ChatItem(id: "c1", kind: .compacted))
        guard case .assistant(let text, _, _, _) = collapsed[2].kind else {
            throw TestFailure(description: "expected answer after compacted")
        }
        try expectEqual(text, "after")
    }

    static func looksInFlightWhenLastAssistantStillRunning() throws {
        let idle = [
            ChatItem(id: "u1", kind: .user("hi")),
            ChatItem(id: "a1", kind: .assistant(text: "done", tools: [], thinking: "", incomplete: false)),
        ]
        try expect(!ChatLogic.looksInFlight(idle))
        try expect(!ChatLogic.looksInFlight([ChatItem(id: "u1", kind: .user("hi"))]))
        let running = [
            ChatItem(id: "u1", kind: .user("go")),
            ChatItem(
                id: "a1",
                kind: .assistant(
                    text: "",
                    tools: [ToolItem(id: "t1", name: "bash", status: "running", detail: "ls")],
                    thinking: "",
                    incomplete: true
                )
            ),
        ]
        try expect(ChatLogic.looksInFlight(running))
    }

    static func resumeSendingMovesInFlightAssistantIntoDraft() throws {
        let items = [
            ChatItem(id: "u1", kind: .user("go")),
            ChatItem(
                id: "a1",
                kind: .assistant(
                    text: "looking",
                    tools: [ToolItem(id: "t1", name: "bash", status: "running", detail: "ls")],
                    thinking: "",
                    incomplete: true
                )
            ),
        ]
        let resumed = ChatLogic.resumeSending(from: items)
        try expectEqual(resumed.messages.map(\.id), ["u1"])
        try expectEqual(resumed.draftText, "looking")
        try expectEqual(resumed.draftTools.map(\.id), ["t1"])
        try expect(!resumed.showWorking)
    }

    static func resumeSendingFoldsCurrentTurnIntoOneDraft() throws {
        let items = [
            ChatItem(id: "u1", kind: .user("分析原因")),
            ChatItem(
                id: "a1",
                kind: .assistant(
                    text: "先看知识库",
                    tools: [
                        ToolItem(id: "t1", name: "read", status: "completed"),
                        ToolItem(id: "t2", name: "grep", status: "completed"),
                    ],
                    thinking: "",
                    incomplete: false
                )
            ),
            ChatItem(
                id: "a2",
                kind: .assistant(
                    text: "",
                    tools: [ToolItem(id: "t3", name: "bash", status: "running", detail: "log")],
                    thinking: "",
                    incomplete: true
                )
            ),
        ]
        let resumed = ChatLogic.resumeSending(from: items)
        try expectEqual(resumed.messages.map(\.id), ["u1"])
        try expectEqual(resumed.draftText, "先看知识库")
        try expectEqual(resumed.draftTools.map(\.id), ["t1", "t2", "t3"])
        try expect(!resumed.showWorking)

        let visible = ChatLogic.visibleMessages(
            from: BotChat(
                messages: resumed.messages,
                draftText: resumed.draftText,
                draftTools: resumed.draftTools,
                isSending: true,
                showWorking: resumed.showWorking
            )
        )
        try expectEqual(visible.map(\.id), ["u1", "draft"])
        guard case .assistant(let text, let tools, _, let incomplete) = visible[1].kind else {
            throw TestFailure(description: "expected single running draft")
        }
        try expectEqual(text, "先看知识库")
        try expectEqual(tools.map(\.id), ["t1", "t2", "t3"])
        try expect(incomplete)
    }

    static func resumeSendingFoldsCompletedTurnInsteadOfExtraWorking() throws {
        let items = [
            ChatItem(id: "u1", kind: .user("分析原因")),
            ChatItem(
                id: "a1",
                kind: .assistant(
                    text: "三次更正都成功了",
                    tools: [
                        ToolItem(id: "t1", name: "read", status: "completed"),
                        ToolItem(id: "t2", name: "grep", status: "completed"),
                    ],
                    thinking: "",
                    incomplete: false
                )
            ),
        ]
        let resumed = ChatLogic.resumeSending(from: items)
        try expectEqual(resumed.messages.map(\.id), ["u1"])
        try expectEqual(resumed.draftText, "三次更正都成功了")
        try expectEqual(resumed.draftTools.map(\.id), ["t1", "t2"])
        try expect(!resumed.showWorking)

        let visible = ChatLogic.visibleMessages(
            from: BotChat(
                messages: resumed.messages,
                draftText: resumed.draftText,
                draftTools: resumed.draftTools,
                isSending: true,
                showWorking: resumed.showWorking
            )
        )
        try expectEqual(visible.map(\.id), ["u1", "draft"])
        guard case .assistant(let text, let tools, _, let incomplete) = visible[1].kind else {
            throw TestFailure(description: "expected single running draft")
        }
        try expectEqual(text, "三次更正都成功了")
        try expectEqual(tools.map(\.id), ["t1", "t2"])
        try expect(incomplete)
    }

    static func resumeSendingShowsWorkingWhenTurnStillOpen() throws {
        let items = [
            ChatItem(id: "u1", kind: .user("go")),
        ]
        let resumed = ChatLogic.resumeSending(from: items)
        try expectEqual(resumed.messages.map(\.id), ["u1"])
        try expectEqual(resumed.draftText, "")
        try expect(resumed.draftTools.isEmpty)
        try expect(resumed.showWorking)
    }

    static func executionFailedOnlyWhenEveryStepFailed() throws {
        try expect(!ChatLogic.executionFailed([]))
        try expect(!ChatLogic.executionFailed([
            ToolItem(id: "1", name: "read", status: "completed"),
            ToolItem(id: "2", name: "websearch", status: "error"),
        ]))
        try expect(ChatLogic.executionFailed([
            ToolItem(id: "1", name: "read", status: "error"),
            ToolItem(id: "2", name: "websearch", status: "failed"),
        ]))
    }

    static func previewTextFallsBackToAttachmentName() throws {
        let image = ChatAttachment(name: "shot.png", mime: "image/png", uri: "file:///tmp/shot.png")
        let onlyFile = ChatItem(id: "u", kind: .user(""), attachments: [image])
        let twoFiles = ChatItem(
            id: "u2",
            kind: .user("  "),
            attachments: [image, ChatAttachment(name: "a.txt", mime: "text/plain", uri: "file:///tmp/a.txt")]
        )
        try expectEqual(ChatLogic.previewText(onlyFile), "shot.png")
        try expectEqual(ChatLogic.previewText(twoFiles), "2 个附件")
        try expectEqual(ChatLogic.sessionTitle(text: "", files: [image]), "shot.png")
        try expectEqual(ChatLogic.sessionTitle(text: " hello ", files: [image]), "hello")
        try expectEqual(ChatLogic.mimeType(forFileName: "a.PNG"), "image/png")
        try expectEqual(ChatLogic.mimeType(forFileName: "notes.md"), "text/markdown")
        try expectEqual(ChatLogic.mimeType(forURI: "data:image/jpeg;base64,xx", fileName: "x"), "image/jpeg")
    }

    static func lastPreviewUsesNewestMessage() throws {
        try expectEqual(
            ChatLogic.lastPreview(from: [
                ChatItem(id: "u", kind: .user("TASK-42")),
                ChatItem(id: "a", kind: .assistant(text: "改动已落在分支 task-42-export 上", tools: [], thinking: "", incomplete: false)),
            ]),
            "改动已落在分支 task-42-export 上"
        )
        try expectNil(ChatLogic.lastPreview(from: []))
    }

    static func recentTimeLabelMatchesWeChatStyle() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        calendar.firstWeekday = 2

        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9, _ minute: Int = 5) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
        }

        let now = date(2026, 12, 4, 15, 32)
        try expectEqual(ChatLogic.recentTimeLabel(date(2026, 12, 4, 9, 5), now: now, calendar: calendar), "09:05")
        try expectEqual(ChatLogic.recentTimeLabel(date(2026, 12, 4, 15, 32), now: now, calendar: calendar), "15:32")
        try expectEqual(ChatLogic.recentTimeLabel(date(2026, 12, 3, 23, 50), now: now, calendar: calendar), "昨天 23:50")
        try expectEqual(ChatLogic.recentTimeLabel(date(2026, 12, 3, 11, 58), now: now, calendar: calendar), "昨天 11:58")
        try expectEqual(ChatLogic.recentTimeLabel(date(2026, 12, 1, 10, 0), now: now, calendar: calendar), "星期二")
        try expectEqual(ChatLogic.recentTimeLabel(date(2026, 11, 20, 8, 0), now: now, calendar: calendar), "11月20日")
        try expectEqual(ChatLogic.recentTimeLabel(date(2025, 3, 5, 8, 0), now: now, calendar: calendar), "2025/3/5")

        let monday = date(2026, 12, 7, 10, 0)
        try expectEqual(ChatLogic.recentTimeLabel(date(2026, 12, 4, 9, 5), now: monday, calendar: calendar), "12月4日")
    }

    static func messageTimeLabelKeepsClock() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        calendar.firstWeekday = 2

        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9, _ minute: Int = 5) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
        }

        let now = date(2026, 12, 4, 15, 32)
        try expectEqual(ChatLogic.messageTimeLabel(date(2026, 12, 4, 9, 5), now: now, calendar: calendar), "09:05")
        try expectEqual(ChatLogic.messageTimeLabel(date(2026, 12, 3, 23, 50), now: now, calendar: calendar), "昨天 23:50")
        try expectEqual(ChatLogic.messageTimeLabel(date(2026, 11, 20, 8, 0), now: now, calendar: calendar), "11月20日 08:00")
        try expectEqual(ChatLogic.messageTimeLabel(date(2025, 3, 5, 8, 0), now: now, calendar: calendar), "2025/3/5 08:00")
    }

    static func collapseKeepsSentAt() throws {
        let sent = Date(timeIntervalSince1970: 1_735_372_800)
        let items = [
            ChatItem(
                id: "t1",
                kind: .assistant(
                    text: "looking",
                    tools: [ToolItem(id: "tool-1", name: "read", status: "completed", detail: "file.md")],
                    thinking: "",
                    incomplete: false
                ),
                sentAt: sent
            ),
            ChatItem(
                id: "a1",
                kind: .assistant(text: "done", tools: [], thinking: "", incomplete: false),
                sentAt: Date(timeIntervalSince1970: 1_735_373_000)
            ),
        ]
        let collapsed = ChatLogic.collapseExecutions(items)
        try expectEqual(collapsed.count, 2)
        try expectEqual(collapsed[0].sentAt, sent)
        try expectEqual(collapsed[1].sentAt, Date(timeIntervalSince1970: 1_735_373_000))
    }

    static func collapseHidesQuestionTools() throws {
        let items = [
            ChatItem(
                id: "q1",
                kind: .assistant(
                    text: "",
                    tools: [ToolItem(id: "t1", name: "question", status: "running")],
                    thinking: "",
                    incomplete: true
                )
            ),
            ChatItem(id: "a1", kind: .assistant(text: "done", tools: [], thinking: "", incomplete: false)),
        ]
        let collapsed = ChatLogic.collapseExecutions(items)
        try expectEqual(collapsed.count, 1)
        guard case .assistant(let text, let tools, _, _) = collapsed[0].kind else {
            throw TestFailure(description: "expected answer without question tool")
        }
        try expectEqual(text, "done")
        try expect(tools.isEmpty)
    }

    static func visibleMessagesHidesQuestionDraftWhileWaiting() throws {
        let form = OCForm(
            id: "frm_1",
            sessionID: "s1",
            title: "Question",
            fields: [OCFormField(key: "q1", title: "选一个", options: [OCFormOption(value: "a", label: "A")])]
        )
        let chat = BotChat(
            messages: [ChatItem(id: "u1", kind: .user("go"))],
            draftTools: [ToolItem(id: "t1", name: "question", status: "running")],
            isSending: true,
            showWorking: true,
            pendingForm: form
        )
        let visible = ChatLogic.visibleMessages(from: chat)
        try expectEqual(visible.map(\.id), ["u1"])
    }

    static func sidebarPreviewPrefersPendingForm() throws {
        let form = OCForm(id: "frm_1", sessionID: "s1", title: "Question", fields: [])
        let waiting = BotChat(isSending: true, pendingForm: form)
        try expectEqual(ChatLogic.sidebarPreview(from: waiting, stored: "旧预览"), "等待回答")
        try expectEqual(ChatLogic.sidebarPreview(from: BotChat(isSending: true), stored: "旧预览"), "思考中")
        try expectEqual(ChatLogic.sidebarPreview(from: BotChat(), stored: "你好"), "你好")
        try expectEqual(ChatLogic.sidebarPreview(from: BotChat(), stored: "  "), "还没有消息")
    }

    static func contentRevisionIgnoresComposer() throws {
        var chat = BotChat(messages: [ChatItem(id: "u1", kind: .user("hi"))], composer: "a")
        let first = ChatLogic.contentRevision(from: chat)
        chat.composer = "abc"
        try expectEqual(ChatLogic.contentRevision(from: chat), first)
        chat.draftAttachments = [ChatAttachment(name: "a.png", mime: "image/png", uri: "data:image/png;base64,aa")]
        try expectEqual(ChatLogic.contentRevision(from: chat), first)
    }

    static func contentRevisionTracksDraftAndToolOutputLength() throws {
        var chat = BotChat(
            messages: [ChatItem(id: "u1", kind: .user("go"))],
            draftText: "hi",
            draftTools: [ToolItem(id: "t1", name: "read", status: "running", output: "ab")],
            isSending: true
        )
        let first = ChatLogic.contentRevision(from: chat)
        chat.draftText = "hello"
        try expect(ChatLogic.contentRevision(from: chat) != first)
        chat.draftText = "hi"
        try expectEqual(ChatLogic.contentRevision(from: chat), first)
        chat.draftTools[0].output = "abcd"
        try expect(ChatLogic.contentRevision(from: chat) != first)
    }
}
