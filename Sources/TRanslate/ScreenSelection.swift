import AppKit
import ScreenCaptureKit

struct Capture {
    let image: CGImage
    let rect: NSRect // position à l'écran, en points
    let screen: NSScreen
}

/// Fige les écrans puis laisse l'utilisateur tracer une zone.
@MainActor
final class ScreenSelection {
    private var windows: [NSWindow] = []
    private var continuation: CheckedContinuation<Capture?, Never>?
    private var activation: NSObjectProtocol?

    func run() async throws -> Capture? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        var frozen: [(NSScreen, CGImage)] = []
        for screen in NSScreen.screens {
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            guard let display = content.displays.first(where: { $0.displayID == id }) else { continue }
            let config = SCStreamConfiguration()
            config.width = Int(screen.frame.width * screen.backingScaleFactor)
            config.height = Int(screen.frame.height * screen.backingScaleFactor)
            config.showsCursor = false
            let filter = SCContentFilter(display: display, excludingWindows: [])
            frozen.append((screen, try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)))
        }
        guard !frozen.isEmpty else { return nil }

        // macOS n'affiche le curseur en croix que si l'app est active. L'écran étant figé, ça ne se voit pas ;
        // on rend ensuite la main à l'app précédente.
        let previous = NSWorkspace.shared.frontmostApplication
        let capture = await select(frozen)
        if let previous, previous != .current {
            previous.activate()
            for _ in 0..<20 where NSApp.isActive { try? await Task.sleep(for: .milliseconds(20)) }
        }
        return capture
    }

    private func select(_ frozen: [(NSScreen, CGImage)]) async -> Capture? {
        await withCheckedContinuation { c in
            continuation = c
            for (screen, image) in frozen {
                let w = KeyPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                w.level = .screenSaver
                w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
                w.animationBehavior = .none
                w.isReleasedWhenClosed = false
                let view = SelectionView(image: image) { [weak self] rect in self?.finish(rect, image, screen) }
                w.contentView = view
                w.setFrame(screen.frame, display: true)
                w.orderFrontRegardless()
                w.makeFirstResponder(view)
                windows.append(w)
            }
            (windows.first { $0.frame.contains(NSEvent.mouseLocation) } ?? windows[0]).makeKey()
            activation = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in NSCursor.crosshair.set() }
            NSApp.activate(ignoringOtherApps: true)
            NSCursor.crosshair.set()
        }
    }

    private func finish(_ rect: NSRect?, _ image: CGImage, _ screen: NSScreen) {
        guard let c = continuation else { return }
        continuation = nil
        if let activation { NotificationCenter.default.removeObserver(activation) }
        NSCursor.arrow.set()
        windows.forEach { $0.close() }
        windows = []
        guard let rect else { return c.resume(returning: nil) }
        let scale = CGFloat(image.width) / screen.frame.width
        let pixels = CGRect(x: rect.minX * scale, y: (screen.frame.height - rect.maxY) * scale,
                            width: rect.width * scale, height: rect.height * scale).integral
        guard let crop = image.cropping(to: pixels) else { return c.resume(returning: nil) }
        c.resume(returning: Capture(image: crop, rect: rect.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY), screen: screen))
    }
}

/// Panneau sans bordure capable de recevoir le clavier sans activer l'app.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class SelectionView: NSView {
    private let image: NSImage
    private let done: (NSRect?) -> Void
    private var start: NSPoint?
    private var selection = NSRect.zero

    init(image: CGImage, done: @escaping (NSRect?) -> Void) {
        self.image = NSImage(cgImage: image, size: .zero)
        self.done = done
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Plus fiable que les « cursor rects » sur un panneau sans bordure.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .inVisibleRect],
                                       owner: self))
    }
    override func cursorUpdate(with e: NSEvent) { NSCursor.crosshair.set() }
    override func mouseEntered(with e: NSEvent) { NSCursor.crosshair.set() }
    override func mouseMoved(with e: NSEvent) { NSCursor.crosshair.set() }

    override func draw(_ dirty: NSRect) {
        image.draw(in: bounds)
        NSColor.black.withAlphaComponent(0.3).setFill()
        let shade = NSBezierPath(rect: bounds)
        shade.appendRect(selection)
        shade.windingRule = .evenOdd
        shade.fill()
        if !selection.isEmpty {
            NSColor.white.setStroke()
            NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5)).stroke()
        }
    }

    override func mouseDown(with e: NSEvent) {
        start = convert(e.locationInWindow, from: nil)
        selection = .zero
    }

    override func mouseDragged(with e: NSEvent) {
        NSCursor.crosshair.set()
        guard let s = start else { return }
        let p = convert(e.locationInWindow, from: nil)
        selection = NSRect(x: min(s.x, p.x), y: min(s.y, p.y), width: abs(s.x - p.x), height: abs(s.y - p.y))
            .intersection(bounds).integral
        needsDisplay = true
    }

    override func mouseUp(with e: NSEvent) {
        done(selection.width >= 8 && selection.height >= 8 ? selection : nil)
    }

    override func rightMouseDown(with e: NSEvent) { done(nil) }
    override func keyDown(with e: NSEvent) { if e.keyCode == 53 { done(nil) } }
}
