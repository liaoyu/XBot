import Foundation
import XBotCore

enum FormParsingTests {
    static func parsesNestedFormCreatedPayload() throws {
        let form = FormParsing.form(from: [
            "form": [
                "id": "frm_1",
                "sessionID": "ses_1",
                "title": "Question",
                "fields": [
                    [
                        "key": "q1",
                        "type": "string",
                        "title": "第一版怎么拿出来？",
                        "description": "Select one answer",
                        "options": [
                            ["value": "explicit", "label": "显式「记住」", "description": "用户挑出来才记"],
                            ["value": "both", "label": "显式 + 自动"],
                            ["label": "Type your own answer..."],
                        ],
                        "custom": true,
                    ],
                ],
            ],
        ])
        try expectEqual(form?.id, "frm_1")
        try expectEqual(form?.sessionID, "ses_1")
        try expectEqual(form?.title, "Question")
        try expectEqual(form?.fields.count, 1)
        try expectEqual(form?.fields.first?.title, "第一版怎么拿出来？")
        try expectEqual(form?.fields.first?.custom, true)
        try expectEqual(FormParsing.visibleOptions(in: form!.fields[0]).map(\.value), ["explicit", "both"])
        try expectEqual(FormParsing.heading(for: form!), "请选择")
        try expectEqual(FormParsing.hint(for: form!.fields[0]), "请选择一项")
    }

    static func choiceAnswerUsesOptionValue() throws {
        let form = sampleChoiceForm()
        var draft = FormDraft()
        try expect(!FormParsing.canSubmit(form, draft: draft))
        draft.choice["q1"] = "explicit"
        try expect(FormParsing.canSubmit(form, draft: draft))
        let answer = FormParsing.answerPayload(form, draft: draft)
        try expectEqual(answer["q1"] as? String, "explicit")
    }

    static func customAnswerSendsTypedText() throws {
        let form = sampleChoiceForm()
        var draft = FormDraft()
        draft.choice["q1"] = FormParsing.customChoice
        try expect(!FormParsing.canSubmit(form, draft: draft))
        draft.custom["q1"] = "  只做显式记住  "
        try expect(FormParsing.canSubmit(form, draft: draft))
        let answer = FormParsing.answerPayload(form, draft: draft)
        try expectEqual(answer["q1"] as? String, "只做显式记住")
    }

    static func multiselectAnswerJoinsCustomText() throws {
        let form = OCForm(
            id: "frm_2",
            sessionID: "ses_1",
            title: "Question",
            fields: [
                OCFormField(
                    key: "pick",
                    type: "multiselect",
                    title: "选几个",
                    required: true,
                    options: [
                        OCFormOption(value: "a", label: "A"),
                        OCFormOption(value: "b", label: "B"),
                    ],
                    custom: true
                ),
            ]
        )
        var draft = FormDraft()
        draft.multi["pick"] = ["a"]
        draft.custom["pick"] = "其他"
        try expect(FormParsing.canSubmit(form, draft: draft))
        let answer = FormParsing.answerPayload(form, draft: draft)
        try expectEqual(answer["pick"] as? [String], ["a", "其他"])
    }

    static func booleanAnswerSendsTrueFalse() throws {
        let form = OCForm(
            id: "frm_3",
            sessionID: "ses_1",
            title: "确认",
            fields: [OCFormField(key: "ok", type: "boolean", title: "继续？", required: true)]
        )
        var draft = FormDraft()
        try expect(!FormParsing.canSubmit(form, draft: draft))
        draft.flags["ok"] = false
        try expect(FormParsing.canSubmit(form, draft: draft))
        try expectEqual(FormParsing.answerPayload(form, draft: draft)["ok"] as? Bool, false)
    }

    static func initialDraftUsesMatchingDefault() throws {
        let form = OCForm(
            id: "frm_4",
            sessionID: "ses_1",
            title: "Question",
            fields: [
                OCFormField(
                    key: "q1",
                    title: "选一个",
                    options: [
                        OCFormOption(value: "a", label: "A"),
                        OCFormOption(value: "b", label: "B"),
                    ],
                    custom: true,
                    defaultString: "b"
                ),
            ]
        )
        let draft = FormParsing.initialDraft(for: form)
        try expectEqual(draft.choice["q1"], "b")
        try expect(FormParsing.canSubmit(form, draft: draft))
    }

    private static func sampleChoiceForm() -> OCForm {
        OCForm(
            id: "frm_1",
            sessionID: "ses_1",
            title: "Question",
            fields: [
                OCFormField(
                    key: "q1",
                    title: "第一版怎么拿出来？",
                    required: true,
                    options: [
                        OCFormOption(value: "explicit", label: "显式「记住」"),
                        OCFormOption(value: "both", label: "显式 + 自动"),
                    ],
                    custom: true
                ),
            ]
        )
    }
}
