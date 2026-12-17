import AppKit
import Combine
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
    @Published var zoom: CGFloat = 1
    /// Branché par le panneau, qui adapte sa taille au zoom.
    var setZoom: (CGFloat, NSPoint?) -> Void = { _, _ in }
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
            let density = CGFloat(image.width) / capture.rect.width // 2 sur un écran Retina
            let minimum = CGFloat(Preferences.shared.minimumFontSize) * density
            // Définition plus haute, pour rester net au zoom, tant que l'image garde une taille raisonnable.
            let wanted = density >= 2 ? 2 : 4, pixels = image.width * image.height
            let resolution = (1...wanted).last { pixels * $0 * $0 <= 60_000_000 } ?? 1
            guard let out = await Task.detached(operation: {
                ImageRenderer.render(image, translations: items, minimumFontSize: minimum, resolution: resolution)
            }).value else {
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

/// Barre de boutons sous l'image.
struct ResultBar: View {
    @ObservedObject var model: ResultModel
    let close: () -> Void
    static let barHeight: CGFloat = 46

    var body: some View {
        bar
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.12)))
            .frame(height: Self.barHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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
                zoomControls
            }
            Button(action: close) { Image(systemName: "xmark") }
                .keyboardShortcut(.cancelAction).help("Fermer sans enregistrer")
        }
        .fixedSize(horizontal: model.state == .done, vertical: true)
    }

    private var zoomControls: some View {
        HStack(spacing: 2) {
            Button { model.setZoom(model.zoom / 1.25, nil) } label: { Image(systemName: "minus.magnifyingglass") }
                .disabled(model.zoom <= ZoomView.range.lowerBound).help("Dézoomer (⌘ −)")
            Button("\(Int((model.zoom * 100).rounded())) %") { model.setZoom(1, nil) }
                .monospacedDigit().help("Revenir à 100 % (⌘ 0)")
            Button { model.setZoom(model.zoom * 1.25, nil) } label: { Image(systemName: "plus.magnifyingglass") }
                .disabled(model.zoom >= ZoomView.range.upperBound).help("Zoomer (⌘ +), ou pincer sur l'image")
        }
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

/// Fenêtre du résultat : l'image, exactement par-dessus la zone capturée, et la barre de boutons dessous.
@MainActor
final class ResultWindow: KeyPanel {
    private let model: ResultModel
    private let zoomView: ZoomView
    private let bar: NSView
    private let screenArea: NSRect
    private var observer: AnyCancellable?
    static let minimumWidth: CGFloat = 560

    init(_ capture: Capture, close: @escaping () -> Void) {
        model = ResultModel(capture)
        zoomView = ZoomView(size: capture.rect.size)
        let host = NSHostingView(rootView: ResultBar(model: model, close: close))
        host.sizingOptions = []
        bar = host
        screenArea = capture.screen.visibleFrame
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        contentView = NSView()
        contentView?.addSubview(zoomView)
        contentView?.addSubview(bar)

        place(image: capture.rect.size, topLeft: NSPoint(x: capture.rect.minX, y: capture.rect.maxY))
        zoomView.image = model.displayed
        zoomView.onZoom = { [weak self] in self?.setZoom($0, at: $1) }
        model.setZoom = { [weak self] in self?.setZoom($0, at: $1) }
        // objectWillChange précède le changement : on lit la nouvelle image au tour suivant.
        observer = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in
            guard let self else { return }
            zoomView.image = model.displayed
        }
    }

    /// La fenêtre grandit avec le zoom jusqu'à remplir l'écran ; au-delà, on fait défiler l'image.
    func setZoom(_ value: CGFloat, at point: NSPoint?) {
        var zoom = min(max(value, ZoomView.range.lowerBound), ZoomView.range.upperBound)
        if abs(zoom - 1) < 0.03 { zoom = 1 }
        guard zoom != model.zoom else { return }
        let base = model.capture.rect.size
        let size = zoom == 1 ? base : NSSize(
            width: min(base.width * zoom, max(screenArea.width, base.width)),
            height: min(base.height * zoom, max(screenArea.height - ResultBar.barHeight, base.height)))
        // On garde le centre de l'image en place.
        let old = convertToScreen(zoomView.frame)
        place(image: size, topLeft: NSPoint(x: old.midX - size.width / 2, y: old.midY + size.height / 2))
        zoomView.apply(zoom, at: point)
        model.zoom = zoom
    }

    private func place(image size: NSSize, topLeft: NSPoint) {
        let full = NSSize(width: max(size.width, Self.minimumWidth), height: size.height + ResultBar.barHeight)
        var origin = NSPoint(x: topLeft.x, y: topLeft.y - full.height)
        origin.x = max(min(origin.x, screenArea.maxX - full.width), screenArea.minX)
        origin.y = max(min(origin.y, max(screenArea.maxY, model.capture.rect.maxY) - full.height), screenArea.minY) // barre toujours visible
        setFrame(NSRect(origin: origin, size: full), display: true)
        bar.frame = NSRect(x: 0, y: 0, width: full.width, height: ResultBar.barHeight)
        zoomView.frame = NSRect(x: 0, y: ResultBar.barHeight, width: size.width, height: size.height)
        zoomView.tile()
        invalidateShadow()
    }

    /// ⌘+, ⌘− et ⌘0, quelle que soit la disposition du clavier (sur AZERTY, + et 0 demandent Maj).
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.modifierFlags.intersection([.command, .option, .control]) == .command {
            switch e.charactersIgnoringModifiers {
            case "+", "=": setZoom(model.zoom * 1.25, at: nil); return true
            case "-", "_": setZoom(model.zoom / 1.25, at: nil); return true
            case "0", "à": setZoom(1, at: nil); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: e)
    }
}

@MainActor
enum ResultPanel {
    private static var current: ResultWindow?

    static func show(_ capture: Capture) {
        close()
        current = ResultWindow(capture, close: close)
        current?.makeKeyAndOrderFront(nil)
    }

    static func close() {
        current?.close()
        current?.contentView = nil
        current = nil
    }
}
