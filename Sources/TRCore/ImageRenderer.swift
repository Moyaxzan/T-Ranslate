import AppKit
import CoreText

/// Efface le texte d'origine et réécrit la traduction au même endroit, avec une taille,
/// une graisse et une couleur estimées à partir des pixels.
public enum ImageRenderer {
    /// - minimumFontSize: taille visée au minimum, en pixels de `image`. Respectée tant que la place le permet :
    ///   le texte ne recouvre jamais ce qui l'entoure.
    /// - resolution: facteur de définition du résultat, pour que le texte reste net quand on zoome.
    public static func render(_ image: CGImage, translations: [(block: TextBlock, text: String)],
                              minimumFontSize: CGFloat = 0, resolution: Int = 1) -> CGImage? {
        guard let bitmap = Bitmap(image) else { return nil }
        // Toutes les mesures se font sur l'image intacte, avant d'effacer quoi que ce soit.
        let jobs = translations.enumerated()
            .filter { normalized($0.element.block.text) != normalized($0.element.text) && !$0.element.text.isEmpty }
            .map { (index: $0.offset, style: Style.measure($0.element.block, in: bitmap), item: $0.element) }
        for job in jobs { for line in job.item.block.lines { erase(line.box, in: bitmap) } }

        // Place prise par chaque bloc : celle d'origine, puis celle de la traduction une fois posée.
        var occupied = translations.map { t in t.block.lines.map { $0.box.insetBy(dx: 0, dy: $0.box.height * 0.15) } }
        let placed = jobs.map { job in
            let others = occupied.enumerated().filter { $0.offset != job.index }.flatMap(\.element)
            let l = layout(job.item.text, style: job.style, minimum: minimumFontSize, avoiding: others,
                           color: bitmap.cgColor(job.style.ink))
            occupied[job.index] = [l.rect]
            return l
        }

        let k = max(1, resolution)
        var context = bitmap.context
        if k > 1 {
            guard let erased = context.makeImage(),
                  let big = CGContext(data: nil, width: bitmap.width * k, height: bitmap.height * k, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: context.colorSpace!, bitmapInfo: context.bitmapInfo.rawValue) else { return nil }
            big.interpolationQuality = .none // chaque pixel d'origine reste intact
            big.scaleBy(x: CGFloat(k), y: CGFloat(k))
            big.draw(erased, in: CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))
            context = big
        }
        for l in placed { for line in l.lines {
            context.textPosition = CGPoint(x: line.x, y: CGFloat(bitmap.height) - line.baseline)
            CTLineDraw(line.line, context)
        } }
        return context.makeImage()
    }

    private static func normalized(_ s: String) -> String {
        s.lowercased().filter { !$0.isWhitespace }
    }

    // MARK: Mesure

    enum Align { case left, center, right }

    struct Style {
        var ink: RGB
        var fontSize: CGFloat
        var font: (CGFloat) -> NSFont
        var align: Align
        var area: CGRect      // zone où le texte traduit peut s'étendre
        var baseline: CGFloat // ligne de base de la première ligne
        var pitch: CGFloat?   // interligne d'origine, si plusieurs lignes
        var top: CGFloat      // limites verticales à ne pas dépasser
        var bottom: CGFloat

        static func measure(_ block: TextBlock, in b: Bitmap) -> Style {
            let h = block.lineHeight
            let box = block.box
            let first = block.lines[0]

            // Encre : distance au fond, colonne par colonne pour suivre les dégradés.
            let rect = PixelRect(first.box, inset: -h * 0.12, in: b)
            let under = smooth((rect.x0..<rect.x1).map { x in
                let t = b[x, rect.y0], u = b[x, rect.y1 - 1]
                return RGB((t.r + u.r) / 2, (t.g + u.g) / 2, (t.b + u.b) / 2)
            }, max(2, Int(h / 3)))
            var colors: [RGB] = [], dist: [Double] = []
            for y in rect.y0..<rect.y1 { for x in rect.x0..<rect.x1 {
                let c = b[x, y]; colors.append(c); dist.append(c.distance(under[x - rect.x0]))
            } }
            let peak = max(dist.sorted()[min(dist.count - 1, dist.count * 99 / 100)], 1)
            let ink = RGB.median(zip(colors, dist).filter { $0.1 >= peak * 0.85 }.map(\.0))
            let map = InkMap(width: rect.width, height: rect.height, values: dist.map { min($0 / peak, 1) })
            let match = FontMatcher.match(first.text, ink: map)
                ?? FontMatcher.Match(make: { .systemFont(ofSize: $0) }, size: h * 0.8, baseline: CGFloat(rect.height) * 0.75)

            // Espace libre autour du bloc. On compare chaque pixel à son voisin, pas à une couleur
            // fixe : un dégradé doux passe, le bord d'un bouton ou une lettre arrête la recherche.
            let pr = PixelRect(box, inset: -2, in: b)
            func step(_ x: Int, _ y: Int, _ px: Int, _ py: Int) -> Bool { b[x, y].distance(b[px, py]) < 10 }
            func columnClear(_ x: Int, _ from: Int) -> Bool { (pr.y0..<pr.y1).allSatisfy { step(x, $0, from, $0) } }
            let right = freeRun(from: pr.x1, to: b.width, step: 1) { columnClear($0, max($0 - 2, pr.x1 - 1)) }
            let left = freeRun(from: pr.x0 - 1, to: -1, step: -1) { columnClear($0, min($0 + 2, pr.x0)) }

            // Bord de conteneur (bouton, cadre) : toute la colonne change. Un texte voisin, non.
            func isEdge(_ x: Int, inner: Int) -> Bool {
                guard x >= 0, x < b.width else { return false }
                return (pr.y0..<pr.y1).filter { !step(x, $0, inner, $0) }.count > pr.height * 9 / 10
            }
            let edgeR = pr.x1 + right, edgeL = pr.x0 - 1 - left
            let boxedRight = (0...2).contains { isEdge(edgeR + $0, inner: max(edgeR - 2, 0)) }
            let boxedLeft = (0...2).contains { isEdge(edgeL - $0, inner: min(edgeL + 2, b.width - 1)) }

            let multi = block.lines.count > 1
            func spread(_ f: (CGRect) -> CGFloat) -> CGFloat {
                let v = block.lines.map { f($0.box) }; return v.max()! - v.min()!
            }
            let align: Align
            if multi {
                align = spread(\.midX) < 0.4 * h && spread(\.minX) > 0.8 * h ? .center : .left
            } else if boxedLeft, boxedRight, right > 2, abs(right - left) <= max(4, Int(h * 0.35)) {
                align = .center
            } else if CGFloat(right) < 2 * h, CGFloat(left) > 4 * h, boxedRight || edgeR >= b.width {
                align = .right
            } else {
                align = .left
            }

            let margin = h * 0.4
            let growRight = max(0, CGFloat(right) - margin)
            let growLeft = max(0, CGFloat(left) - margin)
            var area = box
            let inkLeft = CGFloat(rect.x0) + (match.left ?? box.minX - CGFloat(rect.x0))
            if align == .left, abs(inkLeft - area.minX) < h * 0.5 {
                area = CGRect(x: inkLeft, y: area.minY, width: area.maxX - inkLeft, height: area.height)
            }
            switch align {
            case .center: area = area.insetBy(dx: -min(growLeft, growRight), dy: 0)
            case .right: area = CGRect(x: area.minX - growLeft, y: area.minY, width: area.width + growLeft, height: area.height)
            // Un paragraphe garde sa largeur, à peu de chose près.
            case .left: area.size.width += multi ? min(growRight, h) : growRight
            }
            // Hauteur libre au-dessus et en dessous, sur toute la largeur que le texte peut occuper.
            let cols = PixelRect(area, in: b)
            func rowClear(_ y: Int, _ from: Int) -> Bool { (cols.x0..<cols.x1).allSatisfy { step($0, y, $0, from) } }
            let below = freeRun(from: pr.y1, to: b.height, step: 1) { rowClear($0, max($0 - 2, pr.y1 - 1)) }
            let above = freeRun(from: pr.y0 - 1, to: -1, step: -1) { rowClear($0, min($0 + 2, pr.y0)) }
            let growDown = min(max(0, CGFloat(below) - h * 0.25), h * 3)
            let growUp = multi ? 0 : min(max(0, CGFloat(above) - h * 0.25), h * 3)
            let pitch = multi
                ? (block.lines.last!.box.midY - first.box.midY) / CGFloat(block.lines.count - 1) : nil
            return Style(ink: ink, fontSize: match.size, font: match.make, align: align,
                         area: area, baseline: CGFloat(rect.y0) + match.baseline, pitch: pitch,
                         top: box.minY - growUp, bottom: box.maxY + growDown)
        }
    }

    private static func freeRun(from: Int, to: Int, step: Int, _ ok: (Int) -> Bool) -> Int {
        var n = 0, i = from
        while i != to, (step > 0 ? i < to : i > to), ok(i) { n += 1; i += step }
        return n
    }

    private static func border(of r: PixelRect, in b: Bitmap) -> [RGB] {
        (r.x0..<r.x1).flatMap { [b[$0, r.y0], b[$0, r.y1 - 1]] } + (r.y0..<r.y1).flatMap { [b[r.x0, $0], b[r.x1 - 1, $0]] }
    }

    // MARK: Effacement

    static func erase(_ box: CGRect, in b: Bitmap) {
        let r = PixelRect(box, inset: -max(2, box.height * 0.08), in: b)
        let ring = border(of: r, in: b)
        let bg = RGB.median(ring)
        let uniform = ring.filter { $0.distance(bg) < 8 }.count > ring.count * 85 / 100
        if uniform {
            for y in r.y0..<r.y1 { for x in r.x0..<r.x1 { b[x, y] = bg } }
            return
        }
        // Fond dégradé ou photo : interpolation entre les bords, lissés pour éviter les traînées.
        let radius = max(2, Int(box.height / 4))
        let top = smooth((r.x0..<r.x1).map { b[$0, r.y0] }, radius)
        let bottom = smooth((r.x0..<r.x1).map { b[$0, r.y1 - 1] }, radius)
        let left = smooth((r.y0..<r.y1).map { b[r.x0, $0] }, radius)
        let right = smooth((r.y0..<r.y1).map { b[r.x1 - 1, $0] }, radius)
        for y in 0..<r.height { for x in 0..<r.width {
            let weighted = [(top[x], y), (bottom[x], r.height - 1 - y), (left[y], x), (right[y], r.width - 1 - x)]
            var c = RGB(0, 0, 0), total = 0.0
            for (k, d) in weighted {
                let w = 1 / Double((d + 1) * (d + 1))
                c.r += k.r * w; c.g += k.g * w; c.b += k.b * w; total += w
            }
            b[r.x0 + x, r.y0 + y] = RGB(c.r / total, c.g / total, c.b / total)
        } }
    }

    private static func smooth(_ v: [RGB], _ radius: Int) -> [RGB] {
        v.indices.map { i in RGB.median(Array(v[max(0, i - radius)...min(v.count - 1, i + radius)])) }
    }

    // MARK: Dessin

    private static func wrap(_ text: String, font: NSFont, color: CGColor, width: CGFloat) -> [CTLine] {
        let string = NSAttributedString(string: text, attributes: [
            .font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color])
        let setter = CTTypesetterCreateWithAttributedString(string)
        var lines: [CTLine] = [], start = 0
        while start < string.length {
            let n = max(1, CTTypesetterSuggestLineBreak(setter, start, Double(width)))
            lines.append(CTTypesetterCreateLine(setter, CFRange(location: start, length: n)))
            start += n
        }
        return lines
    }

    struct Layout {
        var lines: [(line: CTLine, x: CGFloat, baseline: CGFloat)]
        var rect: CGRect
        var fontSize: CGFloat
    }

    /// Cherche la plus grande taille qui tient dans la zone, sans toucher aux autres textes.
    static func layout(_ text: String, style: Style, minimum: CGFloat, avoiding others: [CGRect], color: CGColor) -> Layout {
        let width = style.area.width + 2
        let language = CFStringTokenizerCopyBestStringLanguage(text as CFString, CFRange(location: 0, length: min(text.utf16.count, 200)))
        let rtl = NSLocale.characterDirection(forLanguage: language as String? ?? "en") == .rightToLeft
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)

        func place(_ scale: CGFloat, tight: Bool) -> (layout: Layout, fits: Bool) {
            let f = style.font(style.fontSize * scale)
            let lines = wrap(text, font: f, color: color, width: width)
            let compact = f.pointSize * 1.2
            let pitch = style.pitch.map { tight ? min($0 * scale, compact) : $0 * scale } ?? compact
            // Texte réduit ou agrandi : on le garde centré verticalement sur la première ligne d'origine.
            var y = style.baseline - (1 - scale) * style.font(style.fontSize).capHeight / 2
            if style.pitch == nil { y -= CGFloat(lines.count - 1) * pitch / 2 }
            let up = f.ascender * 0.85
            let height = up + CGFloat(lines.count - 1) * pitch - f.descender
            let untouched = lines.count == 1 && scale <= 1
            if !untouched, style.pitch == nil { y = max(min(y, style.bottom - height + up), style.top + up) }

            var widest: CGFloat = 0
            let out = lines.enumerated().map { i, line in
                let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
                widest = max(widest, w)
                let x = switch style.align {
                case .center: style.area.midX - w / 2
                case .right: style.area.maxX - w
                case .left: rtl ? style.area.maxX - w : style.area.minX
                }
                return (line: line, x: x, baseline: y + CGFloat(i) * pitch)
            }
            let left = out.map(\.x).min() ?? style.area.minX
            let rect = CGRect(x: left, y: y - up, width: widest, height: height)
            let tolerance = f.pointSize * 0.15
            var fits = untouched || (rect.minY >= style.top - tolerance && rect.maxY <= style.bottom + tolerance)
            if fits { fits = !others.contains { $0.intersects(rect) } }
            // Ne jamais couper un mot en deux.
            if fits, lines.count > 1, words.count > 1 {
                fits = words.allSatisfy { ($0 as NSString).size(withAttributes: [.font: f]).width <= width }
            }
            return (Layout(lines: out, rect: rect, fontSize: f.pointSize), fits)
        }

        let wanted = minimum / style.fontSize
        let start = min(max(1, wanted), 3)
        func scales(to floor: CGFloat) -> [CGFloat] { Array(stride(from: start, through: min(floor, start), by: -0.04)) }
        let comfortable = max(0.8, min(wanted, start))
        // 1. Même disposition que l'original, un peu réduite au besoin.
        for s in scales(to: comfortable) {
            let p = place(s, tight: false)
            if p.fits, style.pitch != nil || p.layout.lines.count == 1 { return p.layout }
        }
        // 2. Retour à la ligne et interligne resserré, avant de réduire davantage.
        for s in scales(to: 0.4) {
            let p = place(s, tight: true)
            if p.fits { return p.layout }
        }
        return place(0.4, tight: true).layout
    }
}
