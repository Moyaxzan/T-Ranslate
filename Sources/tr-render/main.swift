// Outil de dev. Usage : tr-render entrée.png sortie.png [source|auto] [cible] [traductions.json] [taille min en px] [définition]
//         tr-render --update /chemin/T-ranslate.app   (teste la mise à jour de cette app)
// Le JSON ({"texte source": "traduction"}) remplace le traducteur, pour tester le rendu seul.
import AppKit
import TRCore
import Translation

@available(macOS 26.0, *)
func run() async throws {
    let args = CommandLine.arguments
    if args.count == 3, args[1] == "--update" {
        guard let updater = Bundle(path: args[2]).flatMap(Updater.init(bundle:)) else { print("app non configurée"); exit(1) }
        do {
            guard let release = try await updater.check() else { return print("à jour") }
            print("disponible:", release.version)
            try await updater.install(release)
            print("installée")
        } catch { print("ERREUR:", error.localizedDescription) }
        return
    }
    guard args.count >= 3,
          let src = NSImage(contentsOfFile: args[1])?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else { print("usage: tr-render in.png out.png [source|auto] [cible] [traductions.json]"); exit(2) }

    let wanted = args.count > 3 && args[3] != "auto" ? Locale.Language(identifier: args[3]) : nil
    let target = Locale.Language(identifier: args.count > 4 ? args[4] : "fr")
    let availability = LanguageAvailability()
    let blocks = try await TextRecognizer.recognize(src, source: wanted)
    let supported = await availability.supportedLanguages
    guard let source = wanted ?? TextRecognizer.detectLanguage(blocks, among: supported)
    else { print("langue inconnue"); exit(1) }
    print("source:", source.maximalIdentifier, "statut:", await availability.status(from: source, to: target))

    let texts: [String]
    if args.count > 5 {
        let map = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: URL(fileURLWithPath: args[5])))
        texts = blocks.map { map[$0.text] ?? $0.text }
    } else {
        let session = TranslationSession(installedSource: source, target: target)
        texts = try await session.translations(from: blocks.map { .init(sourceText: $0.text) }).map(\.targetText)
    }
    for (b, t) in zip(blocks, texts) { print("[\(b.lines.count)] \(b.text)  =>  \(t)") }
    let image = ImageRenderer.render(
        src, translations: zip(blocks, texts).map { ($0, $1) },
        minimumFontSize: args.count > 6 ? CGFloat(Double(args[6]) ?? 0) : 0,
        resolution: args.count > 7 ? Int(args[7]) ?? 1 : 1)!
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: args[2]))
}

if #available(macOS 26.0, *) { try await run() } else { print("macOS 26 requis"); exit(2) }
