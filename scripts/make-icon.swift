import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let set = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] { for scale in [1, 2] {
    let px = pt * scale, s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let box = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    NSGradient(starting: .systemIndigo, ending: .systemBlue)!
        .draw(in: NSBezierPath(roundedRect: box, xRadius: s * 0.18, yRadius: s * 0.18), angle: 60)
    let conf = NSImage.SymbolConfiguration(pointSize: s * 0.4, weight: .medium).applying(.init(paletteColors: [.white]))
    let g = NSImage(systemSymbolName: "translate", accessibilityDescription: nil)!.withSymbolConfiguration(conf)!
    g.draw(in: NSRect(x: (s - g.size.width) / 2, y: (s - g.size.height) / 2, width: g.size.width, height: g.size.height))
    try rep.representation(using: .png, properties: [:])!
        .write(to: set.appending(path: "icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"))
} }
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", out.path]
try p.run(); p.waitUntilExit()
try? FileManager.default.removeItem(at: set)
exit(p.terminationStatus)
