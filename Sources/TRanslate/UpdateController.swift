import AppKit
import TRCore

@MainActor
final class UpdateController: ObservableObject {
    static let shared = UpdateController()
    @Published var busy = false
    @Published var status: String?
    @Published var available: Updater.Release?

    private let updater = Updater()
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    var configured: Bool { updater != nil }

    private init() { if updater == nil { status = "Aucun repo GitHub n'est configuré." } }

    /// Vérification discrète au lancement.
    func checkQuietly() async { available = try? await updater?.check() }

    func checkAndOffer() {
        guard let updater, !busy else { return }
        busy = true
        status = "Recherche d'une mise à jour…"
        Task {
            defer { busy = false }
            do {
                guard let release = try await updater.check() else {
                    available = nil
                    status = "T-ranslate est à jour."
                    alert("T-ranslate est à jour", "Version \(version)")
                    return
                }
                available = release
                status = "Version \(release.version) disponible."
                let a = NSAlert()
                a.messageText = "La version \(release.version) est disponible"
                a.informativeText = String(release.notes.prefix(600))
                a.addButton(withTitle: "Update")
                a.addButton(withTitle: "Plus tard")
                NSApp.activate()
                guard a.runModal() == .alertFirstButtonReturn else { return }
                status = "Installation…"
                try await updater.install(release)
                relaunch()
            } catch {
                status = error.localizedDescription
                alert("Mise à jour impossible", error.localizedDescription)
            }
        }
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate()
        a.runModal()
    }

    private func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "sh",
                       String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        do { try p.run() } catch { status = "Mise à jour installée. Relancez T-ranslate."; return }
        NSApp.terminate(nil)
    }
}
