import Foundation

public enum FormParsing {
    public static let customChoice = "__custom__"

    public static func form(from data: [String: Any]) -> OCForm? {
        let root = (data["form"] as? [String: Any]) ?? data
        let id = JSONValue.string(root, "id")
        let sessionID = JSONValue.string(root, "sessionID")
        guard let id, !id.isEmpty, let sessionID, !sessionID.isEmpty else { return nil }
        let title = JSONValue.string(root, "title")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rows = root["fields"] as? [[String: Any]] ?? []
        return OCForm(
            id: id,
            sessionID: sessionID,
            title: title,
            fields: rows.compactMap(field(from:))
        )
    }

    public static func field(from raw: [String: Any]) -> OCFormField? {
        let key = JSONValue.string(raw, "key")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty else { return nil }
        let type = JSONValue.string(raw, "type") ?? "string"
        let options = (raw["options"] as? [[String: Any]] ?? []).compactMap(option(from:))
        return OCFormField(
            key: key,
            type: type,
            title: JSONValue.string(raw, "title")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            description: JSONValue.string(raw, "description")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            required: raw["required"] as? Bool ?? !options.isEmpty,
            hidden: raw["hidden"] as? Bool ?? false,
            placeholder: JSONValue.string(raw, "placeholder")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            options: options,
            custom: raw["custom"] as? Bool ?? false,
            minItems: int(raw["minItems"]) ?? 0,
            maxItems: int(raw["maxItems"]),
            defaultString: JSONValue.string(raw, "default"),
            defaultStrings: strings(raw["default"]),
            defaultBool: raw["default"] as? Bool
        )
    }

    public static func option(from raw: [String: Any]) -> OCFormOption? {
        let value = JSONValue.string(raw, "value")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let label = JSONValue.string(raw, "label")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !value.isEmpty || !label.isEmpty else { return nil }
        return OCFormOption(
            value: value.isEmpty ? label : value,
            label: label.isEmpty ? value : label,
            description: JSONValue.string(raw, "description")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        )
    }

    public static func visibleOptions(in field: OCFormField) -> [OCFormOption] {
        field.options.filter { !isBuiltinCustomOption($0) }
    }

    public static func isBuiltinCustomOption(_ option: OCFormOption) -> Bool {
        let label = option.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let value = option.value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return label.hasPrefix("type your own") || value.hasPrefix("type your own")
    }

    public static func heading(for form: OCForm) -> String {
        let title = form.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty || title.caseInsensitiveCompare("Question") == .orderedSame {
            return "请选择"
        }
        return title
    }

    public static func prompt(for field: OCFormField) -> String {
        if !field.title.isEmpty { return field.title }
        return field.description
    }

    public static func hint(for field: OCFormField) -> String {
        let description = field.description
        if description.caseInsensitiveCompare("Select one answer") == .orderedSame {
            return "请选择一项"
        }
        if description.localizedCaseInsensitiveContains("select one") {
            return "请选择一项"
        }
        if field.isMultiselect, description.isEmpty {
            return "可多选"
        }
        return description
    }

    public static func customPlaceholder(for field: OCFormField) -> String {
        if !field.placeholder.isEmpty { return field.placeholder }
        return "自己输入…"
    }

    public static func initialDraft(for form: OCForm) -> FormDraft {
        var draft = FormDraft()
        for field in form.fields where !field.hidden {
            if field.isBoolean {
                if let value = field.defaultBool {
                    draft.flags[field.key] = value
                }
                continue
            }
            if field.isMultiselect {
                let selected = field.defaultStrings.filter { value in
                    visibleOptions(in: field).contains { $0.value == value }
                }
                draft.multi[field.key] = selected
                if let extra = field.defaultStrings.first(where: { value in
                    !visibleOptions(in: field).contains { $0.value == value }
                }) {
                    draft.custom[field.key] = extra
                }
                continue
            }
            if field.isChoice {
                if let value = field.defaultString,
                   visibleOptions(in: field).contains(where: { $0.value == value }) {
                    draft.choice[field.key] = value
                } else if let value = field.defaultString, !value.isEmpty, field.custom {
                    draft.choice[field.key] = customChoice
                    draft.custom[field.key] = value
                }
                continue
            }
            if let value = field.defaultString, !value.isEmpty {
                draft.text[field.key] = value
            }
        }
        return draft
    }

    public static func canSubmit(_ form: OCForm, draft: FormDraft) -> Bool {
        let fields = form.fields.filter { !$0.hidden }
        guard !fields.isEmpty else { return false }
        return fields.allSatisfy { field in
            isFilled(field, draft: draft)
        }
    }

    public static func answerPayload(_ form: OCForm, draft: FormDraft) -> [String: Any] {
        var answer: [String: Any] = [:]
        for field in form.fields where !field.hidden {
            if let value = value(for: field, draft: draft) {
                answer[field.key] = value
            }
        }
        return answer
    }

    private static func isFilled(_ field: OCFormField, draft: FormDraft) -> Bool {
        if field.isBoolean {
            return draft.flags[field.key] != nil
        }
        if field.isMultiselect {
            let selected = selectedMulti(field, draft: draft)
            let minimum = max(field.required ? 1 : 0, field.minItems)
            if let maximum = field.maxItems, selected.count > maximum { return false }
            return selected.count >= minimum
        }
        if field.isChoice {
            guard let choice = draft.choice[field.key], !choice.isEmpty else {
                return !field.required
            }
            if choice == customChoice {
                return !(draft.custom[field.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return true
        }
        if !field.required { return true }
        return !(draft.text[field.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func value(for field: OCFormField, draft: FormDraft) -> Any? {
        if field.isBoolean {
            return draft.flags[field.key]
        }
        if field.isMultiselect {
            let selected = selectedMulti(field, draft: draft)
            return selected.isEmpty ? nil : selected
        }
        if field.isChoice {
            guard let choice = draft.choice[field.key] else { return nil }
            if choice == customChoice {
                let text = (draft.custom[field.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? nil : text
            }
            return choice
        }
        let text = (draft.text[field.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        if field.type == "number" || field.type == "integer", let number = Double(text) {
            if field.type == "integer" { return Int(number) }
            return number
        }
        return text
    }

    private static func selectedMulti(_ field: OCFormField, draft: FormDraft) -> [String] {
        var selected = draft.multi[field.key] ?? []
        let extra = (draft.custom[field.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if field.custom, !extra.isEmpty, !selected.contains(extra) {
            selected.append(extra)
        }
        return selected
    }

    private static func int(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? Double { return Int(value) }
        if let value = value as? String, let parsed = Int(value) { return parsed }
        return nil
    }

    private static func strings(_ value: Any?) -> [String] {
        if let value = value as? [String] { return value }
        if let value = value as? String { return [value] }
        return []
    }
}
