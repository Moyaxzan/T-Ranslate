import AppKit

/// Image zoomable : pincement, ⌘ + molette, double-clic. On déplace l'image en la faisant glisser.
@MainActor
final class ZoomView: NSScrollView {
    static let range: ClosedRange<CGFloat> = 1...8

    /// Demande un nouveau zoom, autour d'un point de l'image (nil = le centre).
    var onZoom: (CGFloat, NSPoint?) -> Void = { _, _ in }
    private let canvas: Canvas

    init(size: NSSize) {
        canvas = Canvas(frame: NSRect(origin: .zero, size: size))
        super.init(frame: canvas.frame)
        documentView = canvas
        drawsBackground = false
        borderType = .noBorder
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        scrollerStyle = .overlay
        allowsMagnification = true
        minMagnification = Self.range.lowerBound
        maxMagnification = Self.range.upperBound
        wantsLayer = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.7).cgColor
    }
    required init?(coder: NSCoder) { fatalError() }

    var image: CGImage? {
        didSet { if image !== oldValue { canvas.layer?.contents = image } }
    }

    func apply(_ zoom: CGFloat, at point: NSPoint?) {
        let center = NSPoint(x: documentVisibleRect.midX, y: documentVisibleRect.midY)
        setMagnification(zoom, centeredAt: point ?? center)
    }

    private func location(_ e: NSEvent) -> NSPoint { canvas.convert(e.locationInWindow, from: nil) }

    override func magnify(with e: NSEvent) { onZoom(magnification * (1 + e.magnification), location(e)) }
    override func smartMagnify(with e: NSEvent) { toggle(e) }

    override func scrollWheel(with e: NSEvent) {
        guard e.modifierFlags.contains(.command) else { return super.scrollWheel(with: e) }
        let delta = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY * 0.01 : e.scrollingDeltaY * 0.1
        onZoom(magnification * (1 + max(-0.5, min(0.5, delta))), location(e))
    }

    fileprivate func toggle(_ e: NSEvent) { onZoom(magnification > 1.01 ? 1 : 2, location(e)) }

    fileprivate var overflows: Bool {
        documentVisibleRect.width < canvas.frame.width - 1 || documentVisibleRect.height < canvas.frame.height - 1
    }

    private final class Canvas: NSView {
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layerContentsRedrawPolicy = .never
            layer?.contentsGravity = .resize
            layer?.minificationFilter = .trilinear
        }
        required init?(coder: NSCoder) { fatalError() }

        private var zoomView: ZoomView? { enclosingScrollView as? ZoomView }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with e: NSEvent) {
            if e.clickCount == 2 { zoomView?.toggle(e) }
            // Image entièrement visible : glisser déplace la fenêtre.
            else if zoomView?.overflows != true { window?.performDrag(with: e) }
        }

        override func mouseDragged(with e: NSEvent) {
            guard let z = zoomView, z.overflows else { return }
            NSCursor.closedHand.set()
            let clip = z.contentView
            var b = clip.bounds
            b.origin.x -= e.deltaX / z.magnification
            b.origin.y += e.deltaY / z.magnification // deltaY est compté vers le bas
            clip.scroll(to: clip.constrainBoundsRect(b).origin)
            z.reflectScrolledClipView(clip)
        }

        override func mouseUp(with e: NSEvent) { NSCursor.arrow.set() }
    }
}
