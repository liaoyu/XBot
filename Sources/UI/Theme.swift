import AppKit
import SwiftUI

enum AppearancePreference: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }
}

enum Theme {
    /// AppKit-side colors. `NSColor(Theme.x)` bridges through SwiftUI and re-resolves on every draw,
    /// which is expensive inside text views; use these directly in AppKit code.
    enum NS {
        static let bg = dynamic(
            light: NSColor(srgbRed: 247 / 255, green: 244 / 255, blue: 236 / 255, alpha: 1),
            dark: NSColor(srgbRed: 24 / 255, green: 24 / 255, blue: 24 / 255, alpha: 1)
        )
        static let text = dynamic(
            light: NSColor(srgbRed: 18 / 255, green: 22 / 255, blue: 32 / 255, alpha: 1),
            dark: NSColor(srgbRed: 214 / 255, green: 214 / 255, blue: 221 / 255, alpha: 1)
        )
        static let textMuted = dynamic(
            light: NSColor(srgbRed: 18 / 255, green: 22 / 255, blue: 32 / 255, alpha: 0.55),
            dark: NSColor(srgbRed: 240 / 255, green: 240 / 255, blue: 240 / 255, alpha: 0.52)
        )
        static let link = dynamic(
            light: NSColor(srgbRed: 0.22, green: 0.40, blue: 0.62, alpha: 1),
            dark: NSColor(srgbRed: 135 / 255, green: 195 / 255, blue: 255 / 255, alpha: 1)
        )
        static let faint = dynamic(
            light: NSColor(white: 0, alpha: 0.06),
            dark: NSColor(srgbRed: 240 / 255, green: 240 / 255, blue: 240 / 255, alpha: 0.07)
        )
        static let hairline = dynamic(
            light: NSColor(white: 0, alpha: 0.08),
            dark: NSColor(srgbRed: 240 / 255, green: 240 / 255, blue: 240 / 255, alpha: 0.075)
        )
        static let rowLine = dynamic(
            light: NSColor(white: 0, alpha: 0.052),
            dark: NSColor(srgbRed: 240 / 255, green: 240 / 255, blue: 240 / 255, alpha: 0.049)
        )
        static let codeKeyword = dynamic(
            light: NSColor(srgbRed: 0.72, green: 0.28, blue: 0.22, alpha: 1),
            dark: NSColor(srgbRed: 130 / 255, green: 210 / 255, blue: 206 / 255, alpha: 1)
        )
        static let codeString = dynamic(
            light: NSColor(srgbRed: 0.22, green: 0.48, blue: 0.34, alpha: 1),
            dark: NSColor(srgbRed: 227 / 255, green: 148 / 255, blue: 220 / 255, alpha: 1)
        )
        static let codeNumber = dynamic(
            light: NSColor(srgbRed: 0.62, green: 0.42, blue: 0.12, alpha: 1),
            dark: NSColor(srgbRed: 235 / 255, green: 200 / 255, blue: 141 / 255, alpha: 1)
        )
        static let codeType = dynamic(
            light: NSColor(srgbRed: 0.28, green: 0.42, blue: 0.64, alpha: 1),
            dark: NSColor(srgbRed: 135 / 255, green: 195 / 255, blue: 255 / 255, alpha: 1)
        )

        fileprivate static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
            NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            }
        }
    }

    static let bg = Color(nsColor: NS.bg)
    static let surface = dynamic(
        light: NSColor(srgbRed: 255 / 255, green: 252 / 255, blue: 246 / 255, alpha: 1),
        dark: NSColor(srgbRed: 34 / 255, green: 34 / 255, blue: 34 / 255, alpha: 1)
    )
    static let surfaceRaised = dynamic(
        light: NSColor(srgbRed: 236 / 255, green: 230 / 255, blue: 216 / 255, alpha: 1),
        dark: NSColor(srgbRed: 38 / 255, green: 38 / 255, blue: 38 / 255, alpha: 1)
    )
    static let text = Color(nsColor: NS.text)
    static let textMuted = Color(nsColor: NS.textMuted)
    static let accent = dynamic(
        light: NSColor(srgbRed: 18 / 255, green: 22 / 255, blue: 32 / 255, alpha: 1),
        dark: NSColor(srgbRed: 129 / 255, green: 161 / 255, blue: 193 / 255, alpha: 1)
    )
    static let onAccent = dynamic(
        light: NSColor(srgbRed: 247 / 255, green: 244 / 255, blue: 236 / 255, alpha: 1),
        dark: NSColor(srgbRed: 25 / 255, green: 28 / 255, blue: 34 / 255, alpha: 1)
    )
    static let faint = Color(nsColor: NS.faint)
    static let hairline = Color(nsColor: NS.hairline)
    static let codeKeyword = Color(nsColor: NS.codeKeyword)
    static let codeString = Color(nsColor: NS.codeString)
    static let codeNumber = Color(nsColor: NS.codeNumber)
    static let codeType = Color(nsColor: NS.codeType)
    static let rail = dynamic(
        light: NSColor(srgbRed: 228 / 255, green: 222 / 255, blue: 208 / 255, alpha: 1),
        dark: NSColor(srgbRed: 20 / 255, green: 20 / 255, blue: 20 / 255, alpha: 1)
    )
    static let selected = dynamic(
        light: NSColor(srgbRed: 240 / 255, green: 235 / 255, blue: 224 / 255, alpha: 1),
        dark: NSColor(srgbRed: 46 / 255, green: 46 / 255, blue: 46 / 255, alpha: 1)
    )

    static let navFont = Font.system(.subheadline, design: .rounded).weight(.semibold)
    static let bodyFont = Font.system(.body, design: .default)
    static let serifFont = Font.system(.title2, design: .serif)
    static let monoFont = Font.system(.caption, design: .monospaced)

    static let windowWidth: CGFloat = 1080
    static let windowHeight: CGFloat = 720
    static let railWidth: CGFloat = 272
    static let railMinWidth: CGFloat = 200
    static let railMaxWidth: CGFloat = 420

    static func clampedRailWidth(_ width: CGFloat) -> CGFloat {
        min(max(width.rounded(), railMinWidth), railMaxWidth)
    }

    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NS.dynamic(light: light, dark: dark))
    }
}

enum BotTint: String, Codable, CaseIterable, Identifiable {
    case cream, moss, rust, sky, gold

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .cream: return Color(red: 0.86, green: 0.80, blue: 0.68)
        case .moss: return Color(red: 0.55, green: 0.68, blue: 0.48)
        case .rust: return Color(red: 0.78, green: 0.46, blue: 0.32)
        case .sky: return Color(red: 0.52, green: 0.66, blue: 0.82)
        case .gold: return Color(red: 0.84, green: 0.70, blue: 0.38)
        }
    }

    var onColor: Color {
        switch self {
        case .cream, .gold: return Color(red: 0.18, green: 0.22, blue: 0.32)
        default: return Color.white.opacity(0.92)
        }
    }

    var label: String {
        switch self {
        case .cream: return "米"
        case .moss: return "苔"
        case .rust: return "赭"
        case .sky: return "雾"
        case .gold: return "金"
        }
    }
}

extension View {
    func themedPopoverSurface() -> some View {
        background(Theme.bg)
            .background(PopoverChrome())
    }
}

private struct PopoverChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> PopoverChromeView {
        PopoverChromeView()
    }

    func updateNSView(_ nsView: PopoverChromeView, context: Context) {
        nsView.paint()
    }
}

private final class PopoverChromeView: NSView {
    private static let fillID = NSUserInterfaceItemIdentifier("xbot.popover.fill")
    private var painting = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        paint()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        paint()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    override func layout() {
        super.layout()
        apply()
    }

    func paint() {
        DispatchQueue.main.async { [weak self] in
            self?.apply()
        }
    }

    private func apply() {
        guard let window, !painting else { return }
        painting = true
        defer { painting = false }
        // SwiftUI paints the body; AppKit paints the arrow. Keep both on the same
        // appearance as the hosting view so Theme.bg and the arrow fill match.
        window.appearance = NSApp.effectiveAppearance
        window.isOpaque = false
        window.backgroundColor = .clear
        let fillColor = resolvedFillColor()
        for effect in visualEffects(in: window) {
            solidify(effect, fillColor: fillColor)
        }
    }

    private func resolvedFillColor() -> CGColor {
        var color = Theme.NS.bg.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            color = Theme.NS.bg.cgColor
        }
        return color
    }

    private func visualEffects(in window: NSWindow) -> [NSVisualEffectView] {
        var result: [NSVisualEffectView] = []
        var stack: [NSView] = []
        if var node = window.contentView {
            stack.append(node)
            while let parent = node.superview {
                stack.append(parent)
                node = parent
            }
        }
        var seen = Set<ObjectIdentifier>()
        while let view = stack.popLast() {
            let id = ObjectIdentifier(view)
            guard seen.insert(id).inserted else { continue }
            if let effect = view as? NSVisualEffectView {
                result.append(effect)
            }
            stack.append(contentsOf: view.subviews)
        }
        return result
    }

    private func solidify(_ effect: NSVisualEffectView, fillColor: CGColor) {
        stripVibrancy(effect)
        effect.appearance = effectiveAppearance
        effect.material = .contentBackground
        effect.blendingMode = .withinWindow
        effect.state = .inactive
        effect.isEmphasized = false
        effect.wantsLayer = true
        effect.layer?.backgroundColor = fillColor
        installFill(in: effect, fillColor: fillColor)
    }

    private func stripVibrancy(_ view: NSView) {
        view.layer?.backgroundFilters = nil
        view.layer?.filters = nil
        view.layer?.compositingFilter = nil
        if let sublayers = view.layer?.sublayers {
            for layer in sublayers {
                layer.backgroundFilters = nil
                layer.filters = nil
                let name = (layer.name ?? "").lowercased()
                if name.contains("backdrop") || name.contains("filter") || name.contains("blur") {
                    layer.isHidden = true
                    layer.opacity = 0
                }
            }
        }
        for sub in view.subviews {
            let name = NSStringFromClass(type(of: sub))
            if name.localizedCaseInsensitiveContains("backdrop") {
                sub.isHidden = true
            }
        }
    }

    private func installFill(in effect: NSVisualEffectView, fillColor: CGColor) {
        let fill = effect.subviews.first { $0.identifier == Self.fillID } ?? makeFill()
        fill.appearance = effectiveAppearance
        fill.frame = effect.bounds
        fill.autoresizingMask = [.width, .height]
        fill.layer?.backgroundColor = fillColor
        syncMask(from: effect, onto: fill)
        fill.needsDisplay = true
        if fill.superview !== effect {
            effect.addSubview(fill, positioned: .below, relativeTo: nil)
        }
    }

    /// Stretch `maskImage` with AppKit cap insets so the popover arrow stays in the mask.
    private func syncMask(from effect: NSVisualEffectView, onto fill: NSView) {
        fill.wantsLayer = true
        let scale = window?.backingScaleFactor ?? 2
        if let image = effect.maskImage, image.size.width > 0, image.size.height > 0,
           let stretched = stretchedMaskImage(image, to: fill.bounds.size, scale: scale) {
            let mask = CALayer()
            mask.contents = stretched
            mask.frame = fill.bounds
            mask.contentsScale = scale
            fill.layer?.mask = mask
        }
    }

    private func stretchedMaskImage(_ image: NSImage, to size: CGSize, scale: CGFloat) -> CGImage? {
        guard size.width > 0, size.height > 0, scale > 0 else { return nil }
        let pixelsWide = max(1, Int((size.width * scale).rounded()))
        let pixelsHigh = max(1, Int((size.height * scale).rounded()))
        guard let ctx = CGContext(
            data: nil,
            width: pixelsWide,
            height: pixelsHigh,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        image.draw(
            in: NSRect(origin: .zero, size: size),
            from: .zero,
            operation: .copy,
            fraction: 1,
            respectFlipped: false,
            hints: nil
        )
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    private func makeFill() -> NSView {
        let fill = PopoverFillView()
        fill.identifier = Self.fillID
        return fill
    }
}

private final class PopoverFillView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { true }

    override var wantsUpdateLayer: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func updateLayer() {
        var color = Theme.NS.bg.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            color = Theme.NS.bg.cgColor
        }
        layer?.backgroundColor = color
    }
}
