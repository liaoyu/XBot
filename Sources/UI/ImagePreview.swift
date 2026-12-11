import AppKit
import QuartzCore
import SwiftUI
import XBotCore

enum ImageFlight {
    static let duration = 0.3
    static let fadeDuration = 0.15
    static let openKick = 28.0 / 3.0
    static let closeKick = 65.0 / 3.0
    static let dim = 0.78
    static let restPadding: CGFloat = 48

    struct Origin: Equatable {
        var frame: CGRect
        var radius: CGFloat
        var fill: Bool
    }

    struct Frame {
        var image: CGRect
        var clip: CGRect
        var radius: CGFloat
        var dim: CGFloat
        var lift: CGFloat
    }

    static func fittedImage(in box: CGRect, natural: CGSize, fill: Bool) -> CGRect {
        guard natural.width > 0, natural.height > 0, box.width > 0, box.height > 0 else { return box }
        let ratio = natural.width / natural.height
        let wide = box.width / box.height > ratio
        let width: CGFloat
        let height: CGFloat
        if fill == wide {
            width = box.width
            height = box.width / ratio
        } else {
            height = box.height
            width = box.height * ratio
        }
        return CGRect(
            x: box.minX + (box.width - width) / 2,
            y: box.minY + (box.height - height) / 2,
            width: width,
            height: height
        )
    }

    static func intersect(_ a: CGRect, _ b: CGRect) -> CGRect {
        let x = max(a.minX, b.minX)
        let y = max(a.minY, b.minY)
        return CGRect(
            x: x,
            y: y,
            width: max(0, min(a.maxX, b.maxX) - x),
            height: max(0, min(a.maxY, b.maxY) - y)
        )
    }

    static func originFrame(_ origin: Origin, natural: CGSize) -> Frame {
        let image = fittedImage(in: origin.frame, natural: natural, fill: origin.fill)
        let clip = intersect(image, origin.frame)
        return Frame(image: image, clip: clip, radius: origin.radius, dim: 0, lift: 0)
    }

    static func restFrame(in overlay: CGRect, natural: CGSize) -> Frame {
        let box = overlay.insetBy(dx: restPadding, dy: restPadding)
        let image = fittedImage(in: box, natural: natural, fill: false)
        return Frame(image: image, clip: image, radius: 0, dim: dim, lift: 1)
    }

    static func lerp(_ a: Frame, _ b: Frame, t: CGFloat) -> Frame {
        Frame(
            image: lerp(a.image, b.image, t: t),
            clip: lerp(a.clip, b.clip, t: t),
            radius: lerp(a.radius, b.radius, t: t),
            dim: lerp(a.dim, b.dim, t: t),
            lift: lerp(a.lift, b.lift, t: t)
        )
    }

    static func lerp(_ a: CGRect, _ b: CGRect, t: CGFloat) -> CGRect {
        CGRect(
            x: lerp(a.minX, b.minX, t: t),
            y: lerp(a.minY, b.minY, t: t),
            width: lerp(a.width, b.width, t: t),
            height: lerp(a.height, b.height, t: t)
        )
    }

    static func lerp(_ a: CGFloat, _ b: CGFloat, t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }
}

final class ImageFlightStore: ObservableObject {
    @Published var previewingID: String?
    private var probes: [String: ProbeEntry] = [:]

    func attach(_ view: FrameProbeView, id: String, radius: CGFloat, fill: Bool) {
        probes[id] = ProbeEntry(view: view, radius: radius, fill: fill)
    }

    func remove(_ id: String) {
        probes.removeValue(forKey: id)
    }

    func origin(for id: String) -> ImageFlight.Origin? {
        guard let entry = probes[id], let view = entry.view else { return nil }
        guard let frame = view.contentFrame(), frame.width > 1, frame.height > 1 else { return nil }
        return ImageFlight.Origin(frame: frame, radius: entry.radius, fill: entry.fill)
    }

    private struct ProbeEntry {
        weak var view: FrameProbeView?
        var radius: CGFloat
        var fill: Bool
    }
}

final class FrameProbeView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func contentFrame() -> CGRect? {
        guard let window, let content = window.contentView else { return nil }
        var local = bounds
        if local.width < 1 || local.height < 1, let superview {
            local = convert(superview.bounds, from: superview)
        }
        guard local.width > 0, local.height > 0 else { return nil }
        var frame = convert(local, to: content)
        if !content.isFlipped {
            frame.origin.y = content.bounds.height - frame.maxY
        }
        return frame
    }
}

struct ImagePreviewRequest: Equatable {
    var images: [ChatAttachment]
    var index: Int
    var origin: ImageFlight.Origin?
}

private struct OpenImagePreviewKey: EnvironmentKey {
    static let defaultValue: (ImagePreviewRequest) -> Void = { _ in }
}

extension EnvironmentValues {
    var openImagePreview: (ImagePreviewRequest) -> Void {
        get { self[OpenImagePreviewKey.self] }
        set { self[OpenImagePreviewKey.self] = newValue }
    }
}

struct AttachmentPreview: View {
    var file: ChatAttachment
    var size: CGFloat = 72

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
    }

    var body: some View {
        shape
            .fill(file.isImage ? Color.clear : Theme.faint)
            .frame(width: size, height: size)
            .overlay {
                if file.isImage, let image = AttachmentImage.thumbnail(file, size: size) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: file.isImage ? "photo" : "doc")
                        .font(.system(size: size > 36 ? 18 : 12, weight: .semibold))
                        .foregroundStyle(Theme.textMuted)
                }
            }
            .clipShape(shape)
            .contentShape(shape)
            .modifier(ImageFlightSource(id: file.id, radius: 8, fill: true, enabled: file.isImage))
    }
}

private struct ImageFlightSource: ViewModifier {
    var id: String
    var radius: CGFloat
    var fill: Bool
    var enabled: Bool
    @EnvironmentObject private var flights: ImageFlightStore

    func body(content: Content) -> some View {
        if enabled {
            content
                .opacity(flights.previewingID == id ? 0 : 1)
                .background {
                    FrameProbe(id: id, radius: radius, fill: fill)
                        .allowsHitTesting(false)
                }
        } else {
            content
        }
    }
}

private struct FrameProbe: NSViewRepresentable {
    var id: String
    var radius: CGFloat
    var fill: Bool
    @EnvironmentObject private var flights: ImageFlightStore

    func makeNSView(context: Context) -> FrameProbeView {
        let view = FrameProbeView()
        flights.attach(view, id: id, radius: radius, fill: fill)
        return view
    }

    func updateNSView(_ view: FrameProbeView, context: Context) {
        flights.attach(view, id: id, radius: radius, fill: fill)
    }

    static func dismantleNSView(_ nsView: FrameProbeView, coordinator: ()) {}
}

private final class PassThroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}

private final class ImageFlightCanvas: NSView {
    var onCloseSettled: (() -> Void)?
    var onBackdropClick: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    var onCopy: (() -> Void)?

    private let dimView = NSView()
    private let clipView = NSView()
    private let imageView = NSImageView()
    private var chromeHost: PassThroughHostingView<LightboxChrome>?
    private var displayLink: CADisplayLink?
    private var timer: Timer?
    private var image = NSImage()
    private var origin = ImageFlight.Origin(frame: .zero, radius: 0, fill: true)
    private var chrome = LightboxChrome.Model()
    private var useFlight = false
    private var closing = false
    private var started = false
    private var value = 0.0
    private var target = 1.0
    private var velocity = 0.0
    private var omega = (2 * Double.pi) / ImageFlight.duration
    private var lastLift: CGFloat = 0

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.zPosition = 10_000
        dimView.wantsLayer = true
        dimView.layer?.backgroundColor = NSColor.black.cgColor
        dimView.alphaValue = 0
        clipView.wantsLayer = true
        clipView.layer?.masksToBounds = true
        imageView.imageScaling = .scaleAxesIndependently
        imageView.wantsLayer = true
        addSubview(dimView)
        addSubview(clipView)
        clipView.addSubview(imageView)
        let host = PassThroughHostingView(rootView: LightboxChrome(model: chrome, lift: 0, closing: false, onClose: { [weak self] in
            self?.onBackdropClick?()
        }, onPrevious: { [weak self] in
            self?.onPrevious?()
        }, onNext: { [weak self] in
            self?.onNext?()
        }))
        host.frame = bounds
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        addSubview(host)
        chromeHost = host
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        stopClock()
    }

    override func layout() {
        super.layout()
        dimView.frame = bounds
        chromeHost?.frame = bounds
        if started {
            paint(progress: CGFloat(value))
        } else if bounds.width > 1 {
            startIfNeeded()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let chrome = chromeHost?.hitTest(point), chrome !== chromeHost {
            return chrome
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if clipView.frame.contains(point) { return }
        onBackdropClick?()
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard clipView.frame.contains(point) else { return }
        let menu = NSMenu()
        menu.addItem(withTitle: "复制", action: #selector(copyImage), keyEquivalent: "")
        menu.items.first?.target = self
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func copyImage() {
        onCopy?()
    }

    func configure(
        image: NSImage,
        origin: ImageFlight.Origin?,
        reduceMotion: Bool,
        chrome: LightboxChrome.Model
    ) {
        self.chrome = chrome
        refreshChrome()
        if started {
            if self.image !== image {
                self.image = image
                imageView.image = image
                paint(progress: CGFloat(value))
            }
            return
        }
        self.image = image
        imageView.image = image
        let live = origin ?? ImageFlight.Origin(frame: .zero, radius: 0, fill: true)
        self.origin = live
        useFlight = !reduceMotion && live.frame.width > 1 && live.frame.height > 1 && image.size != .zero
        started = true
        value = 0
        target = 1
        velocity = useFlight ? ImageFlight.openKick * (target - value) : 0
        omega = (2 * .pi) / (useFlight ? ImageFlight.duration : ImageFlight.fadeDuration)
        startIfNeeded()
    }

    func close() {
        guard !closing else { return }
        closing = true
        refreshChrome()
        target = 0
        if useFlight {
            let overlay = CGRect(origin: .zero, size: bounds.size)
            useFlight = origin.frame.width > 1 && origin.frame.intersects(overlay.insetBy(dx: -8, dy: -8))
        }
        velocity += (useFlight ? ImageFlight.closeKick : 0) * (target - value)
        omega = (2 * .pi) / (useFlight ? ImageFlight.duration : ImageFlight.fadeDuration)
        startClock()
    }

    private func startIfNeeded() {
        guard started, bounds.width > 1 else { return }
        paint(progress: CGFloat(value))
        if displayLink == nil && timer == nil {
            startClock()
        }
    }

    private func refreshChrome() {
        chromeHost?.rootView = LightboxChrome(
            model: chrome,
            lift: lastLift,
            closing: closing,
            onClose: { [weak self] in self?.onBackdropClick?() },
            onPrevious: { [weak self] in self?.onPrevious?() },
            onNext: { [weak self] in self?.onNext?() }
        )
    }

    private func startClock() {
        if displayLink != nil || timer != nil { return }
        if let link = window?.displayLink(target: self, selector: #selector(tick))
            ?? NSApp.keyWindow?.displayLink(target: self, selector: #selector(tick))
            ?? NSScreen.main?.displayLink(target: self, selector: #selector(tick)) {
            link.add(to: .main, forMode: .common)
            displayLink = link
            return
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.advance(1.0 / 60.0)
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func stopClock() {
        displayLink?.invalidate()
        displayLink = nil
        timer?.invalidate()
        timer = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        advance(min(0.1, max(0, link.targetTimestamp - link.timestamp)))
    }

    private func advance(_ dt: Double) {
        step(dt)
        paint(progress: CGFloat(value))
        if abs(value - target) < 0.005, abs(velocity) < 0.02 {
            value = target
            velocity = 0
            paint(progress: CGFloat(target))
            stopClock()
            if closing {
                onCloseSettled?()
            }
        }
    }

    private func step(_ dt: Double) {
        let x0 = value - target
        let v0 = velocity
        if x0 == 0, v0 == 0 { return }
        let w = omega
        let zw = w
        let e = exp(-zw * dt)
        let s = dt
        value = target + e * ((1 + zw * s) * x0 + s * v0)
        velocity = e * ((1 - zw * s) * v0 - w * w * s * x0)
    }

    private func paint(progress: CGFloat) {
        let overlay = CGRect(origin: .zero, size: bounds.size)
        guard overlay.width > 1, overlay.height > 1 else { return }
        let rest = ImageFlight.restFrame(in: overlay, natural: image.size)
        let localOrigin = convertedOrigin()
        let canFly = useFlight
            && localOrigin.frame.width > 1
            && localOrigin.frame.intersects(overlay.insetBy(dx: -8, dy: -8))
        let frame: ImageFlight.Frame
        if canFly {
            frame = ImageFlight.lerp(ImageFlight.originFrame(localOrigin, natural: image.size), rest, t: progress)
        } else {
            frame = ImageFlight.Frame(
                image: rest.image,
                clip: rest.clip,
                radius: rest.radius,
                dim: ImageFlight.lerp(0, ImageFlight.dim, t: progress),
                lift: progress
            )
            clipView.alphaValue = progress
        }
        if canFly {
            clipView.alphaValue = 1
        }
        dimView.frame = bounds
        dimView.alphaValue = frame.dim
        clipView.frame = frame.clip
        clipView.layer?.cornerRadius = frame.radius
        clipView.layer?.cornerCurve = .continuous
        imageView.frame = CGRect(
            x: frame.image.minX - frame.clip.minX,
            y: frame.image.minY - frame.clip.minY,
            width: max(frame.image.width, 1),
            height: max(frame.image.height, 1)
        )
        if abs(lastLift - frame.lift) > 0.01 {
            lastLift = frame.lift
            refreshChrome()
        }
    }

    private func convertedOrigin() -> ImageFlight.Origin {
        origin
    }
}

private final class ImageFlightAnchor: NSView {
    let canvas = ImageFlightCanvas()

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        attach()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        attach()
    }

    deinit {
        canvas.removeFromSuperview()
    }

    func attach() {
        guard let content = window?.contentView ?? NSApp.keyWindow?.contentView else { return }
        if canvas.superview !== content {
            canvas.removeFromSuperview()
            canvas.translatesAutoresizingMaskIntoConstraints = true
            canvas.autoresizingMask = [.width, .height]
            canvas.frame = content.bounds
            canvas.layer?.zPosition = 10_000
            content.addSubview(canvas, positioned: .above, relativeTo: nil)
        } else if canvas.frame != content.bounds {
            canvas.frame = content.bounds
        }
        canvas.layoutSubtreeIfNeeded()
    }
}

private struct ImageFlightRepresentable: NSViewRepresentable {
    var image: NSImage
    var origin: ImageFlight.Origin?
    var reduceMotion: Bool
    var closing: Bool
    var chrome: LightboxChrome.Model
    var onCloseSettled: () -> Void
    var onBackdropClick: () -> Void
    var onPrevious: () -> Void
    var onNext: () -> Void
    var onCopy: () -> Void

    func makeNSView(context: Context) -> ImageFlightAnchor {
        let view = ImageFlightAnchor()
        bind(view)
        return view
    }

    func updateNSView(_ view: ImageFlightAnchor, context: Context) {
        bind(view)
        view.attach()
        view.canvas.configure(image: image, origin: origin, reduceMotion: reduceMotion, chrome: chrome)
        if closing {
            view.canvas.close()
        }
    }

    static func dismantleNSView(_ view: ImageFlightAnchor, coordinator: ()) {
        view.canvas.removeFromSuperview()
    }

    private func bind(_ view: ImageFlightAnchor) {
        view.canvas.onCloseSettled = onCloseSettled
        view.canvas.onBackdropClick = onBackdropClick
        view.canvas.onPrevious = onPrevious
        view.canvas.onNext = onNext
        view.canvas.onCopy = onCopy
    }
}

private struct LightboxChrome: View {
    struct Model {
        var name = ""
        var count = 1
        var index = 0
    }

    var model: Model
    var lift: CGFloat
    var closing: Bool
    var onClose: () -> Void
    var onPrevious: () -> Void
    var onNext: () -> Void

    var body: some View {
        let opacity = lift * lift
        let interactive = lift > 0.99 && !closing
        ZStack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text(model.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .allowsHitTesting(false)
                    if model.count > 1 {
                        Text("\(model.index + 1) / \(model.count)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .allowsHitTesting(false)
                    }
                    Spacer(minLength: 8)
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Color.white.opacity(0.16), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("关闭")
                    .allowsHitTesting(interactive)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.top, 16)
                Spacer()
            }

            if model.count > 1 {
                HStack {
                    nav(symbol: "chevron.left", action: onPrevious)
                    Spacer()
                    nav(symbol: "chevron.right", action: onNext)
                }
                .padding(.horizontal, 18)
                .allowsHitTesting(interactive)
            }
        }
        .opacity(opacity)
        .background(Color.clear)
    }

    private func nav(symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Color.white.opacity(0.18), in: Circle())
        }
        .buttonStyle(.plain)
    }
}

struct ImageLightbox: View {
    var images: [ChatAttachment]
    @Binding var index: Int
    var origin: ImageFlight.Origin?
    var onDismissed: () -> Void

    @EnvironmentObject private var flights: ImageFlightStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var closing = false
    @State private var dismissed = false
    @State private var keyMonitor: Any?

    private var current: ChatAttachment? {
        images.indices.contains(index) ? images[index] : nil
    }

    private var resolvedOrigin: ImageFlight.Origin? {
        if let current, let live = flights.origin(for: current.id) {
            return live
        }
        return origin
    }

    var body: some View {
        Group {
            if let current, let image = AttachmentImage.load(current) {
                ImageFlightRepresentable(
                    image: image,
                    origin: resolvedOrigin,
                    reduceMotion: reduceMotion,
                    closing: closing,
                    chrome: LightboxChrome.Model(name: current.name, count: images.count, index: index),
                    onCloseSettled: finish,
                    onBackdropClick: close,
                    onPrevious: previous,
                    onNext: next,
                    onCopy: { AttachmentImage.copy(current) }
                )
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .onAppear {
            flights.previewingID = current?.id
            NSApp.keyWindow?.makeFirstResponder(nil)
            installKeys()
        }
        .onChange(of: index) { _, _ in
            flights.previewingID = current?.id
        }
        .onDisappear { removeKeys() }
    }

    private func close() {
        guard !closing else { return }
        closing = true
    }

    private func finish() {
        guard !dismissed else { return }
        dismissed = true
        flights.previewingID = nil
        onDismissed()
    }

    private func previous() {
        guard images.count > 1 else { return }
        index = (index - 1 + images.count) % images.count
    }

    private func next() {
        guard images.count > 1 else { return }
        index = (index + 1) % images.count
    }

    private func installKeys() {
        removeKeys()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if closing { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "c" {
                if let current {
                    AttachmentImage.copy(current)
                }
                return nil
            }
            switch event.keyCode {
            case 49:
                if let textView = NSApp.keyWindow?.firstResponder as? NSTextView, textView.hasMarkedText() {
                    return event
                }
                close()
                return nil
            case 53:
                close()
                return nil
            case 123:
                previous()
                return nil
            case 124:
                next()
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeys() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}
