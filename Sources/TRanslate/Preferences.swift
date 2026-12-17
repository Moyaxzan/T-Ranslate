import Foundation
import Translation

@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let d = UserDefaults.standard

    /// Identifiant de langue, ou "auto".
    @Published var source: String { didSet { d.set(source, forKey: "source") } }
    @Published var target: String { didSet { d.set(target, forKey: "target") } }
    @Published var folder: URL { didSet { d.set(folder.path, forKey: "folder") } }
    @Published var shortcut: Shortcut { didSet { d.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut") } }
    /// Taille minimale du texte traduit, en points. 0 = aucune.
    @Published var minimumFontSize: Int { didSet { d.set(minimumFontSize, forKey: "minimumFontSize") } }
    @Published private(set) var languages: [Locale.Language] = []

    private init() {
        source = d.string(forKey: "source") ?? "auto"
        target = d.string(forKey: "target") ?? "fr"
        folder = d.string(forKey: "folder").map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? URL.picturesDirectory.appending(path: "T-ranslate", directoryHint: .isDirectory)
        minimumFontSize = d.object(forKey: "minimumFontSize") as? Int ?? 11
        shortcut = d.data(forKey: "shortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
    }

    func loadLanguages() async {
        let all = await LanguageAvailability().supportedLanguages
        languages = all.sorted { Self.name($0).localizedCompare(Self.name($1)) == .orderedAscending }
        // "fr" peut être annoncé sous la forme "fr-FR" : on s'aligne sur la liste du système.
        func resolve(_ id: String) -> String? {
            if all.contains(where: { $0.minimalIdentifier == id }) { return id }
            let l = Locale.Language(identifier: id)
            return all.first { $0.maximalIdentifier == l.maximalIdentifier }?.minimalIdentifier
                ?? all.first { $0.languageCode == l.languageCode }?.minimalIdentifier
        }
        if source != "auto", let s = resolve(source), s != source { source = s }
        if let t = resolve(target), t != target { target = t }
    }

    static func name(_ l: Locale.Language) -> String {
        let s = Locale(identifier: "fr_FR").localizedString(forIdentifier: l.minimalIdentifier) ?? l.minimalIdentifier
        return s.prefix(1).uppercased() + s.dropFirst()
    }
}
