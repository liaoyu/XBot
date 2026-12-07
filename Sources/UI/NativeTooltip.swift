import AppKit
import SwiftUI

extension View {
    /// Native AppKit tooltip. SwiftUI `.help()` often never appears on `.plain` icon buttons.
    func tooltip(_ text: String) -> some View {
        background(TooltipProbe(text: text))
    }

    func pointerCursor() -> some View {
        overlay {
            PointerCursorProbe()
                .allowsHitTesting(false)
        }
    }
}

private struct TooltipProbe: NSViewRepresentable {
    var text: String

    func makeNSView(context: Context) -> TooltipProbeView {
        let view = TooltipProbeView()
        view.tooltipText = text
        return view
    }

    func updateNSView(_ nsView: TooltipProbeView, context: Context) {
        nsView.tooltipText = text
    }

    static func dismantleNSView(_ nsView: TooltipProbeView, coordinator: ()) {
        nsView.clear()
    }
}

/// Hosts a native tooltip on the probe's superview (the icon button's hit target).
/// Do not re-apply during `layout()`: SwiftUI relayout resets AppKit's tooltip timer.
private final class TooltipProbeView: NSView {
    weak var installedOn: NSView?

    var tooltipText: String = "" {
        didSet {
            guard tooltipText != oldValue else { return }
            apply()
        }
    }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        apply()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        apply()
    }

    func clear() {
        if installedOn?.toolTip == tooltipText {
            installedOn?.toolTip = nil
        }
        installedOn = nil
    }

    private func apply() {
        let next = window == nil ? nil : superview
        if installedOn !== next {
            if installedOn?.toolTip == tooltipText {
                installedOn?.toolTip = nil
            }
            installedOn = next
        }
        let value = tooltipText.isEmpty ? nil : tooltipText
        if next?.toolTip != value {
            next?.toolTip = value
        }
    }
}

private struct PointerCursorProbe: NSViewRepresentable {
    func makeNSView(context: Context) -> PointerCursorView {
        PointerCursorView()
    }

    func updateNSView(_ nsView: PointerCursorView, context: Context) {}
}

private final class PointerCursorView: NSView {
    override func layout() {
        super.layout()
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
