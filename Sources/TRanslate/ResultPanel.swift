import AppKit
import SwiftUI
import Translation
import TRCore

@MainActor
final class ResultModel: ObservableObject {
    enum State: Equatable {
        case working(String)
        case ready           // langues affichées, en attente de « Traduire »
        case done
        case failed(String)
    }

    let capture: Capture
    @Published var state = State.working("Lecture du texte…")
    @Published var translated: CGImage?
    @Published var showOriginal = false
    @Published var saved = false
    @Published var copied = false
    @Published var configuration: TranslationSession.Configuration?
    /// Choix pour cette capture. Vide tant que la langue n'est pas connue.
    @Published var source = "" { didSet { if source != oldValue { refreshStatus() } } }
    @Published var target = Preferences.shared.target { didSet { if target != oldValue { refreshStatus() } } }
    @Published private(set) var status: LanguageAvailability.Status?
    private var blocks: [TextBlock] = []
    /// Langue utilisée pour lire le texte ; nil = détection automatique.
    private var readAs: String?

    init(_ capture: Capture) { self.capture = capture }

    var displayed: CGImage { showOriginal ? capture.image : translated ?? capture.image }

    func start() async {
        let prefs = Preferences.shared
        do {
            if prefs.languages.isEmpty { await prefs.loadLanguages() }
            target = prefs.target
            let automatic = prefs.source == "auto"
            readAs = automatic ? nil : prefs.source
            blocks = try await TextRecognizer.recognize(capture.image, source: readAs.map(Locale.Language.init(identifier:)))
            // Même sans texte trouvé, on laisse choisir la langue : la lecture en dépend.
            if automatic {
                source = TextRecognizer.detectLanguage(blocks, among: prefs.languages)?.minimalIdentifier ?? ""
                state = .ready
            } else {
                source = prefs.source
                await translate()
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Lance la traduction avec les langues affichées.
    func translate() async {
        guard !source.isEmpty else { return }
        let from = Locale.Language(identifier: source), to = Locale.Language(identifier: target)
        do {
            // La langue a été corrigée : on relit le texte dans la bonne langue.
            let detected = TextRecognizer.detectLanguage(blocks, among: Preferences.shared.languages)?.minimalIdentifier
            if readAs != source, readAs != nil || detected != source {
                state = .working("Lecture du texte…")
                blocks = try await TextRecognizer.recognize(capture.image, source: from)
                readAs = source
            }
            guard !blocks.isEmpty else { return state = .failed("Aucun texte trouvé dans cette zone.") }
            switch await LanguageAvailability().status(from: from, to: to) {
            case .unsupported:
                return state = .ready
            case .supported:
                // macOS va proposer le téléchargement : sa fenêtre a besoin de l'app au premier plan.
                state = .working("Téléchargement des langues…")
                NSApp.activate()
            default:
                state = .working("Traduction…")
            }
            let new = TranslationSession.Configuration(source: from, target: to)
            if configuration?.source == new.source, configuration?.target == new.target {
                configuration?.invalidate() // mêmes langues : il faut forcer une nouvelle session
            } else {
                configuration = new
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Revient au choix des langues, après une erreur ou un mauvais résultat.
    func changeLanguages() {
        showOriginal = false
        translated = nil
        saved = false
        copied = false
        refreshStatus()
        state = .ready
    }

    private func refreshStatus() {
        status = nil
        guard !source.isEmpty else { return }
        let (s, t) = (source, target)
        Task {
            let r = await LanguageAvailability().status(from: .init(identifier: s), to: .init(identifier: t))
            if s == source, t == target { status = r }
        }
    }

    func translate(with session: TranslationSession) async {
        do {
            let requests = blocks.enumerated().map {
                TranslationSession.Request(sourceText: $0.element.text, clientIdentifier: String($0.offset)) }
            var pairs: [(block: TextBlock, text: String)] = []
            for r in try await session.translations(from: requests) {
                if let i = r.clientIdentifier.flatMap(Int.init) { pairs.append((blocks[i], r.targetText)) }
            }
            let image = capture.image, items = pairs
            guard let out = await Task.detached(operation: { ImageRenderer.render(image, translations: items) }).value else {
                return state = .failed("Impossible de créer l'image traduite.")
            }
            translated = out
            state = .done
        } catch is CancellationError {
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private var png: Data? {
        guard let translated else { return nil }
        let rep = NSBitmapImageRep(cgImage: translated)
        rep.size = capture.rect.size
        return rep.representation(using: .png, properties: [:])
    }

    func save() {
        guard let png else { return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "yyyy-MM-dd 'à' HH.mm.ss"
        let folder = Preferences.shared.folder
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try png.write(to: folder.appending(path: "T-ranslate \(f.string(from: .now)).png"))
            saved = true
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }

    func copy() {
        guard let png else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(png, forType: .png)
        copied = true
    }
}

struct ResultView: View {
    @ObservedObject var model: ResultModel
    let close: () -> Void
    static let barHeight: CGFloat = 46

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(decorative: model.displayed, scale: 1)
                .resizable()
                .frame(width: model.capture.rect.width, height: model.capture.rect.height)
                .overlay(Rectangle().strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1))
            bar
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.12)))
                .frame(height: Self.barHeight)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .translationTask(model.configuration) { await model.translate(with: $0) }
        .task { await model.start() }
    }

    @ViewBuilder private var bar: some View {
        HStack(spacing: 8) {
            switch model.state {
            case .working(let text):
                ProgressView().controlSize(.small)
                Text(text).lineLimit(1)
            case .ready:
                picker("Langue du texte", $model.source)
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                picker("Langue cible", $model.target)
                Button("Traduire") { Task { await model.translate() } }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(model.source.isEmpty || model.status == .unsupported)
                if model.status == .supported {
                    Image(systemName: "arrow.down.circle").foregroundStyle(.secondary)
                        .help("macOS proposera de télécharger les langues manquantes.")
                } else if model.status == .unsupported {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .help("Cette combinaison de langues n'est pas disponible.")
                }
            case .failed(let text):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(text).lineLimit(1).truncationMode(.tail).help(text)
                languagesButton
            case .done:
                Button(action: model.save) {
                    Label(model.saved ? "Enregistré" : "Save", systemImage: model.saved ? "checkmark" : "square.and.arrow.down")
                }
                .keyboardShortcut("s").buttonStyle(.borderedProminent).disabled(model.saved)
                Button(action: model.copy) {
                    Label(model.copied ? "Copié" : "Copier", systemImage: model.copied ? "checkmark" : "doc.on.doc")
                }
                .keyboardShortcut("c")
                Toggle("Original", isOn: $model.showOriginal).toggleStyle(.button)
                languagesButton
            }
            Button(action: close) { Image(systemName: "xmark") }
                .keyboardShortcut(.cancelAction).help("Fermer sans enregistrer")
        }
        .fixedSize(horizontal: model.state == .done, vertical: true)
    }

    private var languagesButton: some View {
        Button(action: model.changeLanguages) { Image(systemName: "globe") }.help("Changer les langues")
    }

    private func picker(_ title: String, _ selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            if selection.wrappedValue.isEmpty { Text("Choisir…").tag("") }
            ForEach(Preferences.shared.languages, id: \.minimalIdentifier) {
                Text(Preferences.name($0)).tag($0.minimalIdentifier)
            }
        }
        .labelsHidden().frame(maxWidth: 150).help(title)
    }
}

/// Affiche le résultat exactement par-dessus la zone capturée.
@MainActor
enum ResultPanel {
    private static var current: NSPanel?

    static func show(_ capture: Capture) {
        close()
        let visible = capture.screen.visibleFrame
        let size = NSSize(width: max(capture.rect.width, 500), height: capture.rect.height + ResultView.barHeight)
        var origin = NSPoint(x: capture.rect.minX, y: capture.rect.minY - ResultView.barHeight)
        origin.x = max(min(origin.x, visible.maxX - size.width), visible.minX)
        origin.y = max(origin.y, visible.minY) // la barre de boutons reste toujours visible

        let panel = KeyPanel(contentRect: NSRect(origin: origin, size: size),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: ResultView(model: ResultModel(capture), close: close))
        host.sizingOptions = []
        panel.contentView = host
        panel.makeKeyAndOrderFront(nil)
        current = panel
    }

    static func close() {
        current?.close()
        current?.contentView = nil
        current = nil
    }
}
