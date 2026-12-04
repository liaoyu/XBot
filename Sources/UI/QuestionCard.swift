import AppKit
import SwiftUI
import XBotCore

struct QuestionCard: View {
    var form: OCForm
    var onSubmit: (FormDraft) async -> Void
    var onDismiss: () -> Void

    @State private var draft = FormDraft()
    @State private var submitting = false
    @State private var scrollTarget: String?
    @FocusState private var customFocus: String?

    private var fields: [OCFormField] {
        form.fields.filter { !$0.hidden && $0.type != "external" }
    }

    private var canSubmit: Bool {
        !submitting && FormParsing.canSubmit(form, draft: draft)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(fields) { field in
                            fieldBlock(field)
                                .id(field.key)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)
                }
                .frame(maxHeight: 360)
                .onChange(of: scrollTarget) { _, target in
                    guard let target else { return }
                    withAnimation(.easeOut(duration: 0.22)) {
                        proxy.scrollTo(target, anchor: .top)
                    }
                }
            }
            footer
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Theme.hairline)
                        .frame(height: 1)
                }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .top)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.08), radius: 12, y: 3)
        .onAppear { draft = FormParsing.initialDraft(for: form) }
        .onChange(of: form.id) { _, _ in
            draft = FormParsing.initialDraft(for: form)
            submitting = false
            customFocus = nil
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress { press in
            if customFocus != nil { return .ignored }
            if press.key == .return {
                submitIfReady()
                return .handled
            }
            if let digit = press.characters.first, digit.isNumber {
                selectDigit(String(digit))
                return .handled
            }
            return .ignored
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(FormParsing.heading(for: form))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textMuted)
            Spacer(minLength: 0)
        }
    }

    private var footer: some View {
        HStack {
            FooterAction(
                title: "关闭",
                emphasized: false,
                enabled: !submitting,
                action: onDismiss
            )
            Spacer(minLength: 8)
            FooterAction(
                title: "提交",
                emphasized: true,
                enabled: canSubmit,
                busy: submitting,
                action: submitIfReady
            )
        }
    }

    @ViewBuilder
    private func fieldBlock(_ field: OCFormField) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let prompt = FormParsing.prompt(for: field)
            if !prompt.isEmpty {
                Text(prompt)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let hint = FormParsing.hint(for: field)
            if !hint.isEmpty, hint != prompt {
                Text(hint)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
            }
            if field.isBoolean {
                booleanRows(field)
            } else if field.isMultiselect {
                multiRows(field)
            } else if field.isChoice {
                choiceRows(field)
            } else {
                textRow(field)
            }
        }
    }

    private func choiceRows(_ field: OCFormField) -> some View {
        let options = FormParsing.visibleOptions(in: field)
        return VStack(spacing: 6) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                optionRow(
                    selected: draft.choice[field.key] == option.value,
                    badge: index + 1
                ) {
                    draft.choice[field.key] = option.value
                    customFocus = nil
                    advance(from: field)
                } label: {
                    optionLabel(option.label, description: option.description)
                }
            }
            if field.custom {
                customRow(field, badge: options.count + 1, multiple: false)
            }
        }
    }

    private func multiRows(_ field: OCFormField) -> some View {
        let options = FormParsing.visibleOptions(in: field)
        let selected = Set(draft.multi[field.key] ?? [])
        return VStack(spacing: 6) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                optionRow(
                    selected: selected.contains(option.value),
                    badge: index + 1,
                    checkbox: true
                ) {
                    toggleMulti(field, value: option.value)
                } label: {
                    optionLabel(option.label, description: option.description)
                }
            }
            if field.custom {
                customRow(field, badge: options.count + 1, multiple: true)
            }
        }
    }

    private func booleanRows(_ field: OCFormField) -> some View {
        VStack(spacing: 6) {
            optionRow(selected: draft.flags[field.key] == true, badge: 1) {
                draft.flags[field.key] = true
                advance(from: field)
            } label: {
                optionLabel("是", description: "")
            }
            optionRow(selected: draft.flags[field.key] == false, badge: 2) {
                draft.flags[field.key] = false
                advance(from: field)
            } label: {
                optionLabel("否", description: "")
            }
        }
    }

    private func textRow(_ field: OCFormField) -> some View {
        TextField(FormParsing.customPlaceholder(for: field), text: textBinding(field))
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Theme.selected, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func customRow(_ field: OCFormField, badge: Int, multiple: Bool) -> some View {
        let selected = multiple
            ? !(draft.custom[field.key] ?? "").isEmpty || customFocus == field.key
            : draft.choice[field.key] == FormParsing.customChoice
        return HStack(alignment: .center, spacing: 10) {
            Button {
                selectCustom(field, multiple: multiple)
            } label: {
                Image(systemName: mark(selected: selected, checkbox: multiple))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(selected ? Theme.accent : Theme.textMuted)
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)

            Group {
                if selected {
                    TextField(FormParsing.customPlaceholder(for: field), text: customBinding(field))
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .medium))
                        .focused($customFocus, equals: field.key)
                        .onSubmit { commitCustom(field, multiple: multiple) }
                } else {
                    Button {
                        selectCustom(field, multiple: multiple)
                    } label: {
                        Text("自己输入…")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 18)

            Text("\(badge)")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textMuted)
                .frame(width: 20, height: 20)
                .background(Theme.faint, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .modifier(OptionChrome(selected: selected, hoverFill: !selected))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .modifier(OptionHover(enabled: !selected))
        .onTapGesture {
            selectCustom(field, multiple: multiple)
        }
    }

    private func advance(from field: OCFormField) {
        guard let index = fields.firstIndex(where: { $0.key == field.key }) else { return }
        let next = index + 1
        guard fields.indices.contains(next) else { return }
        scrollTarget = fields[next].key
    }

    private func selectCustom(_ field: OCFormField, multiple: Bool) {
        if multiple {
            customFocus = field.key
        } else {
            draft.choice[field.key] = FormParsing.customChoice
            customFocus = field.key
        }
    }

    private func commitCustom(_ field: OCFormField, multiple: Bool) {
        if multiple {
            submitIfReady()
            return
        }
        customFocus = nil
        guard let index = fields.firstIndex(where: { $0.key == field.key }) else {
            submitIfReady()
            return
        }
        if fields.indices.contains(index + 1) {
            advance(from: field)
        } else {
            submitIfReady()
        }
    }

    private func optionRow(
        selected: Bool,
        badge: Int,
        checkbox: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> some View
    ) -> some View {
        OptionRow(
            selected: selected,
            badge: badge,
            checkbox: checkbox,
            action: action,
            label: label
        )
    }

    private func optionLabel(_ title: String, description: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if !description.isEmpty {
                Text(description)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func mark(selected: Bool, checkbox: Bool) -> String {
        if checkbox {
            return selected ? "checkmark.square.fill" : "square"
        }
        return selected ? "largecircle.fill.circle" : "circle"
    }

    private func toggleMulti(_ field: OCFormField, value: String) {
        var selected = draft.multi[field.key] ?? []
        if let index = selected.firstIndex(of: value) {
            selected.remove(at: index)
        } else {
            selected.append(value)
        }
        draft.multi[field.key] = selected
    }

    private func textBinding(_ field: OCFormField) -> Binding<String> {
        Binding(
            get: { draft.text[field.key] ?? "" },
            set: { draft.text[field.key] = $0 }
        )
    }

    private func customBinding(_ field: OCFormField) -> Binding<String> {
        Binding(
            get: { draft.custom[field.key] ?? "" },
            set: { draft.custom[field.key] = $0 }
        )
    }

    private func submitIfReady() {
        guard canSubmit else { return }
        submitting = true
        let snapshot = draft
        Task {
            await onSubmit(snapshot)
            submitting = false
        }
    }

    private func selectDigit(_ characters: String) {
        guard customFocus == nil, let field = fields.first(where: { $0.isChoice || $0.isMultiselect || $0.isBoolean }) else {
            return
        }
        guard let index = Int(characters), index >= 1 else { return }
        if field.isBoolean {
            if index == 1 { draft.flags[field.key] = true }
            if index == 2 { draft.flags[field.key] = false }
            if index == 1 || index == 2 { advance(from: field) }
            return
        }
        let options = FormParsing.visibleOptions(in: field)
        if index <= options.count {
            let value = options[index - 1].value
            if field.isMultiselect {
                toggleMulti(field, value: value)
            } else {
                draft.choice[field.key] = value
                customFocus = nil
                advance(from: field)
            }
            return
        }
        if field.custom, index == options.count + 1 {
            if !field.isMultiselect {
                draft.choice[field.key] = FormParsing.customChoice
            }
            customFocus = field.key
        }
    }
}

private struct OptionRow<Label: View>: View {
    var selected: Bool
    var badge: Int
    var checkbox: Bool
    var action: () -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: mark)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(selected ? Theme.accent : Theme.textMuted)
                    .frame(width: 16)
                label()
                Spacer(minLength: 8)
                Text("\(badge)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textMuted)
                    .frame(width: 20, height: 20)
                    .background(Theme.faint, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .modifier(OptionChrome(selected: selected))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .modifier(OptionHover())
    }

    private var mark: String {
        if checkbox {
            return selected ? "checkmark.square.fill" : "square"
        }
        return selected ? "largecircle.fill.circle" : "circle"
    }
}

private struct FooterAction: View {
    var title: String
    var emphasized: Bool
    var enabled: Bool
    var busy = false
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if busy {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(title)
                    .font(.system(size: 13, weight: emphasized ? .semibold : .medium))
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, emphasized ? 14 : 10)
            .frame(height: 28)
            .background(background, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .modifier(OptionHover(enabled: enabled))
        .onHover { hovering = $0 }
    }

    private var foreground: Color {
        if emphasized {
            return enabled || busy ? Theme.onAccent : Theme.textMuted
        }
        return enabled ? Theme.text : Theme.textMuted
    }

    private var background: Color {
        if emphasized {
            return enabled || busy ? Theme.accent : Theme.faint
        }
        if !enabled { return .clear }
        return hovering ? Theme.faint : Color.clear
    }
}

private struct OptionChrome: ViewModifier {
    var selected: Bool
    var hoverFill = true
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(
                selected ? Theme.selected : (hovering && hoverFill ? Theme.faint : Color.clear),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            )
            .onHover { hovering = $0 }
    }
}

private struct OptionHover: ViewModifier {
    var enabled = true

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.overlay {
                ClickCursor()
                    .allowsHitTesting(false)
            }
        } else {
            content
        }
    }
}

private struct ClickCursor: NSViewRepresentable {
    func makeNSView(context: Context) -> CursorView {
        CursorView()
    }

    func updateNSView(_ nsView: CursorView, context: Context) {}
}

private final class CursorView: NSView {
    override func layout() {
        super.layout()
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
