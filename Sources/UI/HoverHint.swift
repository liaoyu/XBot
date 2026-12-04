import AppKit
import SwiftUI

enum HoverHintEdge {
    case top
    case bottom
}

extension View {
    func hoverHint(_ text: String, edge: HoverHintEdge = .bottom) -> some View {
        modifier(HoverHintModifier(text: text, edge: edge))
    }

    func hoverHintHost() -> some View {
        overlayPreferenceValue(HoverHintPreference.self) { anchor in
            HoverHintCanvas(anchor: anchor)
        }
    }
}

private struct HoverHintAnchor: Equatable {
    var text: String
    var edge: HoverHintEdge
    var windowRect: CGRect
}

private enum HoverHintPreference: PreferenceKey {
    static var defaultValue: HoverHintAnchor? { nil }

    static func reduce(value: inout HoverHintAnchor?, nextValue: () -> HoverHintAnchor?) {
        value = nextValue() ?? value
    }
}

private struct HoverHintModifier: ViewModifier {
    var text: String
    var edge: HoverHintEdge
    @State private var hovering = false
    @State private var shown = false
    @State private var windowRect: CGRect = .zero
    @State private var showTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onHover { isHovering in
                hovering = isHovering
                showTask?.cancel()
                if isHovering {
                    showTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 280_000_000)
                        guard !Task.isCancelled, hovering else { return }
                        shown = true
                    }
                } else {
                    shown = false
                }
            }
            .background {
                WindowRectReporter { windowRect = $0 }
            }
            .preference(
                key: HoverHintPreference.self,
                value: shown && windowRect.width > 1
                    ? HoverHintAnchor(text: text, edge: edge, windowRect: windowRect)
                    : nil
            )
            .onDisappear {
                showTask?.cancel()
                shown = false
            }
            .accessibilityLabel(text)
    }
}

private struct HoverHintCanvas: View {
    var anchor: HoverHintAnchor?
    @State private var hostWindowRect: CGRect = .zero

    var body: some View {
        ZStack {
            WindowRectReporter { hostWindowRect = $0 }
            if let anchor, hostWindowRect.width > 1 {
                let local = Self.localRect(anchor.windowRect, in: hostWindowRect)
                let showBelow = anchor.edge == .bottom
                let useTrailing = local.midX > hostWindowRect.width * 0.5
                let pad: CGFloat = 8
                let gap: CGFloat = 6
                HoverHintBubble(text: anchor.text)
                    .frame(
                        maxWidth: min(280, max(hostWindowRect.width - pad * 2, 1)),
                        alignment: useTrailing ? .trailing : .leading
                    )
                    .padding(.top, showBelow ? local.maxY + gap : pad)
                    .padding(.bottom, showBelow ? pad : max(pad, hostWindowRect.height - local.minY + gap))
                    .padding(.leading, useTrailing ? pad : max(pad, local.minX))
                    .padding(.trailing, useTrailing ? max(pad, hostWindowRect.width - local.maxX) : pad)
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: .infinity,
                        alignment: alignment(showBelow: showBelow, useTrailing: useTrailing)
                    )
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.12), value: anchor?.text)
    }

    private func alignment(showBelow: Bool, useTrailing: Bool) -> Alignment {
        switch (showBelow, useTrailing) {
        case (true, false): return .topLeading
        case (true, true): return .topTrailing
        case (false, false): return .bottomLeading
        case (false, true): return .bottomTrailing
        }
    }

    /// AppKit window coords are bottom-left; SwiftUI overlay is top-left.
    private static func localRect(_ button: CGRect, in host: CGRect) -> CGRect {
        CGRect(
            x: button.minX - host.minX,
            y: host.maxY - button.maxY,
            width: button.width,
            height: button.height
        )
    }
}

private struct HoverHintBubble: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Theme.hairline)
            )
            .shadow(color: Color.black.opacity(0.12), radius: 8, y: 2)
            .fixedSize()
    }
}

private struct WindowRectReporter: NSViewRepresentable {
    var onChange: (CGRect) -> Void

    func makeNSView(context: Context) -> WindowRectView {
        let view = WindowRectView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ nsView: WindowRectView, context: Context) {
        nsView.onChange = onChange
        DispatchQueue.main.async { nsView.report() }
    }
}

private final class WindowRectView: NSView {
    var onChange: ((CGRect) -> Void)?
    private var last: CGRect = .null

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        report()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        report()
    }

    func report() {
        guard window != nil, bounds.width > 0, bounds.height > 0 else { return }
        let rect = convert(bounds, to: nil)
        guard rect != last else { return }
        last = rect
        onChange?(rect)
    }
}
