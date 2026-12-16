import CoreGraphics
import Foundation
import NaturalLanguage
import Vision

public enum TextRecognizer {
    /// `source` nil = détection automatique de la langue.
    public static func recognize(_ image: CGImage, source: Locale.Language?) async throws -> [TextBlock] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        if let source {
            let match = request.supportedRecognitionLanguages.filter { $0.languageCode == source.languageCode }
            let exact = match.filter { $0.script == source.script }
            if let lang = exact.first ?? match.first {
                request.automaticallyDetectsLanguage = false
                request.recognitionLanguages = [lang]
            }
        }
        let size = CGSize(width: image.width, height: image.height)
        let lines: [TextLine] = try await request.perform(on: image).compactMap { o in
            guard let c = o.topCandidates(1).first, c.confidence >= 0.3 else { return nil }
            var text = c.string
            var box = o.boundingBox.toImageCoordinates(size, origin: .upperLeft)
            // La puce reste telle quelle dans l'image : on ne garde que le texte qui la suit.
            var bulleted = false
            if let bullet = text.range(of: #"^\s*[•◦▪●○‣·]\s*"#, options: .regularExpression),
               bullet.upperBound < text.endIndex {
                bulleted = true
                if let rest = c.boundingBox(for: bullet.upperBound..<text.endIndex) {
                    let r = rest.boundingBox.toImageCoordinates(size, origin: .upperLeft)
                    box = CGRect(x: r.minX, y: box.minY, width: box.maxX - r.minX, height: box.height)
                }
                text = String(text[bullet.upperBound...])
            }
            guard box.width > 2, box.height > 4 else { return nil }
            return TextLine(text: text, box: box, startsItem: bulleted)
        }
        return BlockGrouper.group(lines)
    }

    /// Langue dominante du texte, limitée aux langues que le traducteur connaît.
    public static func detectLanguage(_ blocks: [TextBlock], among supported: [Locale.Language]) -> Locale.Language? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(blocks.map(\.text).joined(separator: "\n"))
        let ranked = recognizer.languageHypotheses(withMaximum: 8).sorted { $0.value > $1.value }
        for (lang, _) in ranked {
            let l = Locale.Language(identifier: lang.rawValue)
            let same = supported.filter { $0.languageCode == l.languageCode }
            if let m = same.first(where: { $0.script == l.script }) ?? same.first { return m }
        }
        return nil
    }
}
