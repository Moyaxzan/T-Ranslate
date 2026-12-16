import CoreGraphics
import Foundation

/// Une ligne reconnue par l'OCR. `box` est en pixels, origine en haut à gauche.
public struct TextLine: Equatable {
    public var text: String
    public var box: CGRect
    /// La ligne était précédée d'une puce : elle commence forcément un nouveau bloc.
    public var startsItem: Bool
    public init(text: String, box: CGRect, startsItem: Bool = false) {
        self.text = text; self.box = box; self.startsItem = startsItem
    }
}

/// Un paragraphe : c'est l'unité envoyée à la traduction.
public struct TextBlock: Equatable {
    public var lines: [TextLine]
    public init(lines: [TextLine]) { self.lines = lines }

    public var box: CGRect { lines.dropFirst().reduce(lines[0].box) { $0.union($1.box) } }
    public var lineHeight: CGFloat { lines.map(\.box.height).sorted()[lines.count / 2] }

    public var text: String {
        lines.dropFirst().reduce(lines[0].text) { acc, line in
            if let a = acc.unicodeScalars.last, let b = line.text.unicodeScalars.first, a.isCJK, b.isCJK {
                return acc + line.text
            }
            // Césure en fin de ligne : « trans- / lation ».
            if acc.hasSuffix("-"), acc.dropLast().last?.isLetter == true, line.text.first?.isLowercase == true {
                return acc.dropLast() + line.text
            }
            return acc + " " + line.text
        }
    }
}

extension Unicode.Scalar {
    /// Écritures sans espaces entre les mots (le coréen en utilise, il est donc exclu).
    var isCJK: Bool {
        (0x3040...0x30FF).contains(value) || (0x3400...0x9FFF).contains(value) || (0xF900...0xFAFF).contains(value)
            || (0x3000...0x303F).contains(value) || (0xFF00...0xFFEF).contains(value)
    }
}

public enum BlockGrouper {
    /// Regroupe les lignes en paragraphes, sans fusionner les éléments d'un menu ou d'une liste.
    public static func group(_ lines: [TextLine]) -> [TextBlock] {
        var blocks: [TextBlock] = []
        for line in lines.sorted(by: { ($0.box.minY, $0.box.minX) < ($1.box.minY, $1.box.minX) }) {
            let candidate = blocks.indices
                .filter { continues(blocks[$0], with: line) }
                .max { blocks[$0].box.maxY < blocks[$1].box.maxY }
            if let i = candidate { blocks[i].lines.append(line) } else { blocks.append(TextBlock(lines: [line])) }
        }
        return blocks
    }

    static func continues(_ block: TextBlock, with line: TextLine) -> Bool {
        let last = block.lines.last!
        let h = min(last.box.height, line.box.height)
        guard max(last.box.height, line.box.height) / h < 1.45 else { return false }

        let gap = line.box.minY - last.box.maxY
        guard gap > -0.5 * h, gap < 0.9 * h, line.box.midY > last.box.maxY else { return false }

        let left = abs(line.box.minX - block.box.minX) < 0.8 * h
        let centered = abs(line.box.midX - block.box.midX) < 0.6 * h
        guard left || centered, !line.startsItem, !startsListItem(line.text) else { return false }

        // Une ligne qui commence en minuscule après une ligne assez longue est une suite de phrase.
        if line.text.first?.isLowercase == true, last.text.count >= 12 { return true }

        // Sinon, la ligne précédente doit être « pleine » : le premier mot de la suivante n'y tenait pas.
        let cjk = last.text.unicodeScalars.filter(\.isCJK).count > last.text.count / 2
        guard last.text.count >= (cjk ? 10 : 24) else { return false }
        let firstWord = cjk ? String(line.text.prefix(1)) : String(line.text.prefix { !$0.isWhitespace })
        let charWidth = line.box.width / CGFloat(max(line.text.count, 1))
        let right = max(block.box.maxX, line.box.maxX)
        let slack = (right - last.box.maxX) * (centered && !left ? 2 : 1)
        return slack < CGFloat(firstWord.count + 1) * charWidth + h
    }

    static func startsListItem(_ s: String) -> Bool {
        s.range(of: #"^\s*([•◦▪●○‣·–—*-]\s|\d{1,3}[.)]\s|[a-zA-Z][.)]\s)"#, options: .regularExpression) != nil
    }
}
