import AppKit
import CoreText

/// Carte d'encre (0 = fond, 1 = texte) recadrée sur le texte.
struct InkMap {
    var width: Int, height: Int
    var values: [Double]

    /// Cadre de l'encre dans la carte d'origine.
    struct Bounds { var x0: Int, y0: Int, x1: Int, y1: Int }

    func bounds(threshold: Double = 0.4) -> Bounds? {
        var b = Bounds(x0: width, y0: height, x1: 0, y1: 0)
        for y in 0..<height { for x in 0..<width where values[y * width + x] > threshold {
            b.x0 = min(b.x0, x); b.x1 = max(b.x1, x + 1); b.y0 = min(b.y0, y); b.y1 = max(b.y1, y + 1)
        } }
        return b.x1 > b.x0 && b.y1 > b.y0 ? b : nil
    }

    /// Moyenne par case, pour comparer deux cartes de tailles différentes.
    func resampled(_ b: Bounds, columns: Int, rows: Int) -> [Double] {
        var out = [Double](repeating: 0, count: columns * rows)
        let sx = Double(b.x1 - b.x0) / Double(columns), sy = Double(b.y1 - b.y0) / Double(rows)
        for r in 0..<rows { for c in 0..<columns {
            let xa = b.x0 + Int(Double(c) * sx), xb = max(xa + 1, b.x0 + Int(Double(c + 1) * sx))
            let ya = b.y0 + Int(Double(r) * sy), yb = max(ya + 1, b.y0 + Int(Double(r + 1) * sy))
            var sum = 0.0
            for y in ya..<min(yb, b.y1) { for x in xa..<min(xb, b.x1) { sum += values[y * width + x] } }
            out[r * columns + c] = sum / Double((xb - xa) * (yb - ya))
        } }
        return out
    }
}

enum FontMatcher {
    struct Match {
        var make: (CGFloat) -> NSFont
        var size: CGFloat
        /// Ligne de base, en pixels depuis le haut de la carte d'encre.
        var baseline: CGFloat
        /// Bord gauche de l'encre dans la carte.
        var left: CGFloat?
    }

    private static let candidates: [(CGFloat) -> NSFont] = {
        var list: [(CGFloat) -> NSFont] = [NSFont.Weight.regular, .medium, .semibold, .bold].map { w in
            { .systemFont(ofSize: $0, weight: w) } }
        for name in ["HelveticaNeue", "HelveticaNeue-Bold", "TimesNewRomanPSMT", "TimesNewRomanPS-BoldMT",
                     "Georgia", "Georgia-Bold", "Menlo-Regular", "Menlo-Bold"] where NSFont(name: name, size: 12) != nil {
            list.append { NSFont(name: name, size: $0)! }
        }
        return list
    }()

    /// Cherche la police qui reproduit le mieux les pixels de `text`.
    static func match(_ text: String, ink: InkMap) -> Match? {
        guard let actual = ink.bounds() else { return nil }
        let aw = CGFloat(actual.x1 - actual.x0), ah = CGFloat(actual.y1 - actual.y0)
        let rows = 20, columns = min(300, max(8, Int(aw / ah * CGFloat(rows))))
        let reference = ink.resampled(actual, columns: columns, rows: rows)
        var best: (score: Double, match: Match)?
        for make in candidates {
            let base = max(12, ah)
            guard let (map, baseline) = draw(text, font: make(base)), let b = map.bounds() else { continue }
            let sample = map.resampled(b, columns: columns, rows: rows)
            let sw = aw / CGFloat(b.x1 - b.x0), sh = ah / CGFloat(b.y1 - b.y0)
            // Un mauvais rapport largeur/hauteur trahit une mauvaise police.
            let stretch = abs(Double(log(sw / sh)))
            let score = zip(reference, sample).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(reference.count) + stretch * 0.3
            if best == nil || score < best!.score {
                let scale = min(max(sw, sh * 0.85), sh * 1.15)
                let below = CGFloat(b.y1) - baseline
                best = (score, Match(make: make, size: base * scale, baseline: CGFloat(actual.y1) - below * scale,
                                     left: CGFloat(actual.x0)))
            }
        }
        return best?.match
    }

    private static func draw(_ s: String, font: NSFont) -> (InkMap, CGFloat)? {
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: s, attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)]))
        let w = Int(CTLineGetTypographicBounds(line, nil, nil, nil)) + 12, h = Int(font.pointSize * 2) + 4
        guard w < 20000, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                             space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let raw = ctx.data else { return nil }
        let y = (font.pointSize * 0.6).rounded()
        ctx.textPosition = CGPoint(x: 6, y: y)
        CTLineDraw(line, ctx)
        let p = raw.assumingMemoryBound(to: UInt8.self)
        return (InkMap(width: w, height: h, values: (0..<w * h).map { Double(p[$0]) / 255 }), CGFloat(h) - y)
    }
}
