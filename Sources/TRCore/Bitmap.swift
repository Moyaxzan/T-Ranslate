import CoreGraphics
import Foundation

public struct RGB: Equatable {
    public var r: Double, g: Double, b: Double
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }

    func distance(_ o: RGB) -> Double {
        max(abs(r - o.r), abs(g - o.g), abs(b - o.b))
    }

    static func median(_ colors: [RGB]) -> RGB {
        guard !colors.isEmpty else { return RGB(255, 255, 255) }
        let m = colors.count / 2
        return RGB(colors.map(\.r).sorted()[m], colors.map(\.g).sorted()[m], colors.map(\.b).sorted()[m])
    }
}

/// Image RGBA 8 bits modifiable. Les coordonnées ont leur origine en haut à gauche.
final class Bitmap {
    let width: Int
    let height: Int
    let context: CGContext
    private let data: UnsafeMutablePointer<UInt8>
    private let rowBytes: Int

    init?(_ image: CGImage) {
        width = image.width
        height = image.height
        var space = CGColorSpace(name: CGColorSpace.sRGB)!
        if let s = image.colorSpace, s.model == .rgb, s.supportsOutput { space = s }
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let raw = ctx.data else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        context = ctx
        rowBytes = ctx.bytesPerRow
        data = raw.assumingMemoryBound(to: UInt8.self)
    }

    subscript(x: Int, y: Int) -> RGB {
        get {
            let p = data + y * rowBytes + x * 4
            return RGB(Double(p[0]), Double(p[1]), Double(p[2]))
        }
        set {
            let p = data + y * rowBytes + x * 4
            p[0] = UInt8(min(max(newValue.r, 0), 255))
            p[1] = UInt8(min(max(newValue.g, 0), 255))
            p[2] = UInt8(min(max(newValue.b, 0), 255))
            p[3] = 255
        }
    }

    func cgColor(_ c: RGB) -> CGColor {
        CGColor(colorSpace: context.colorSpace!, components: [c.r / 255, c.g / 255, c.b / 255, 1])!
    }
}

/// Rectangle en pixels entiers, bornes max exclues.
struct PixelRect {
    var x0: Int, y0: Int, x1: Int, y1: Int
    var width: Int { x1 - x0 }
    var height: Int { y1 - y0 }

    init(_ r: CGRect, inset: CGFloat = 0, in b: Bitmap) {
        let q = r.insetBy(dx: inset, dy: inset)
        x0 = min(max(Int(q.minX.rounded(.down)), 0), b.width - 1)
        y0 = min(max(Int(q.minY.rounded(.down)), 0), b.height - 1)
        x1 = max(min(Int(q.maxX.rounded(.up)), b.width), x0 + 1)
        y1 = max(min(Int(q.maxY.rounded(.up)), b.height), y0 + 1)
    }
}
