import AppKit
import SwiftUI

extension NSEvent {
    /// Mouse-wheel notches jump a whole step; trackpads already deliver per-frame deltas.
    var isDiscreteWheel: Bool {
        type == .scrollWheel
            && !hasPreciseScrollingDeltas
            && phase.isEmpty
            && momentumPhase.isEmpty
            && scrollingDeltaY != 0
            && abs(scrollingDeltaY) >= abs(scrollingDeltaX)
    }
}

/// Interpolates discrete mouse-wheel notches on an `NSScrollView`.
final class VerticalWheelSmoother: NSObject {
    weak var scrollView: NSScrollView?

    private static let wheelLineHeight: CGFloat = 40
    private static let timeConstant: CFTimeInterval = 0.06

    private var targetY: CGFloat?
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval = 0

    /// Returns true when the event was consumed as a smoothed notch.
    @discardableResult
    func handle(_ event: NSEvent) -> Bool {
        guard event.isDiscreteWheel, let scrollView else { return false }
        let sign: CGFloat = scrollView.contentView.isFlipped ? -1 : 1
        scroll(by: sign * event.scrollingDeltaY * Self.wheelLineHeight)
        return true
    }

    func stop() {
        link?.invalidate()
        link = nil
        targetY = nil
    }

    private var maxY: CGFloat {
        guard let scrollView else { return 0 }
        return max((scrollView.documentView?.bounds.height ?? 0) - scrollView.contentView.bounds.height, 0)
    }

    private func scroll(by delta: CGFloat) {
        guard let scrollView else { return }
        let base = targetY ?? scrollView.contentView.bounds.origin.y
        targetY = min(max(base + delta, 0), maxY)
        guard link == nil else { return }
        let link = scrollView.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        lastTime = CACurrentMediaTime()
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let scrollView, let target = targetY else {
            stop()
            return
        }
        let now = CACurrentMediaTime()
        let dt = min(max(now - lastTime, 1.0 / 240), 0.05)
        lastTime = now

        let clip = scrollView.contentView
        let scale = scrollView.window?.backingScaleFactor ?? 2
        let current = clip.bounds.origin.y
        let goal = (min(max(target, 0), maxY) * scale).rounded() / scale
        let progress = CGFloat(1 - exp(-dt / Self.timeConstant))
        var next = ((current + (goal - current) * progress) * scale).rounded() / scale
        if next == current || abs(goal - next) < 0.5 {
            next = goal
        }
        clip.setBoundsOrigin(NSPoint(x: clip.bounds.origin.x, y: next))
        scrollView.reflectScrolledClipView(clip)
        if next == goal {
            stop()
        }
    }
}

extension View {
    func smoothDiscreteWheel() -> some View {
        overlay { DiscreteWheelSmoothing() }
    }
}

/// Overlay that intercepts discrete mouse-wheel events for a SwiftUI `ScrollView`.
struct DiscreteWheelSmoothing: NSViewRepresentable {
    func makeNSView(context: Context) -> DiscreteWheelCatcherView {
        DiscreteWheelCatcherView()
    }

    func updateNSView(_ nsView: DiscreteWheelCatcherView, context: Context) {}
}

final class DiscreteWheelCatcherView: NSView {
    private let smoother = VerticalWheelSmoother()

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point), NSApp.currentEvent?.isDiscreteWheel == true else { return nil }
        return self
    }

    override func scrollWheel(with event: NSEvent) {
        smoother.scrollView = nearestScrollView()
        if !smoother.handle(event) {
            nearestScrollView()?.scrollWheel(with: event)
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            smoother.stop()
        }
    }

    private func nearestScrollView() -> NSScrollView? {
        guard let root = window?.contentView else { return nil }
        let probe = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)
        var best: NSScrollView?
        var bestArea = CGFloat.greatestFiniteMagnitude
        collect(from: root, probe: probe, best: &best, bestArea: &bestArea)
        return best
    }

    private func collect(
        from view: NSView,
        probe: NSPoint,
        best: inout NSScrollView?,
        bestArea: inout CGFloat
    ) {
        if let scroll = view as? NSScrollView {
            let frame = scroll.convert(scroll.bounds, to: nil)
            if frame.contains(probe) {
                let area = frame.width * frame.height
                if area < bestArea {
                    bestArea = area
                    best = scroll
                }
            }
        }
        for child in view.subviews {
            collect(from: child, probe: probe, best: &best, bestArea: &bestArea)
        }
    }
}
