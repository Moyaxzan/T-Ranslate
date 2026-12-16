import AppKit
import ScreenCaptureKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var settings: NSWindow?
    private let recorder = ShortcutRecorder()
    private var selecting = false

    func applicationDidFinishLaunching(_ n: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "translate", accessibilityDescription: "T-ranslate")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        HotKey.shared.action = { [weak self] in self?.capture() }
        if !HotKey.shared.register(Preferences.shared.shortcut) {
            recorder.error = "\(Preferences.shared.shortcut.label) est déjà utilisé par une autre app."
            openSettings()
        }
        resetStalePermission()
        Task { await Preferences.shared.loadLanguages() }
        Task { await UpdateController.shared.checkQuietly() }
    }

    /// Sans certificat stable, macOS ne reconnaît plus l'app après une mise à jour : l'autorisation reste
    /// cochée mais n'agit plus. On efface l'ancienne entrée pour que la demande réapparaisse proprement.
    private func resetStalePermission() {
        let key = "lastVersion", version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        let last = UserDefaults.standard.string(forKey: key)
        UserDefaults.standard.set(version, forKey: key)
        guard let last, last != version, !CGPreflightScreenCaptureAccess() else { return }
        resetPermission()
    }

    private func resetPermission() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "ScreenCapture", id]
        guard (try? p.run()) != nil else { return }
        p.waitUntilExit()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, key: String = "") {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        add("Traduire une zone   \(Preferences.shared.shortcut.label)", #selector(capture))
        menu.addItem(.separator())
        add("Réglages…", #selector(openSettings), key: ",")
        let updates = UpdateController.shared
        if updates.configured {
            add(updates.available.map { "Update vers la version \($0.version)…" } ?? "Update…", #selector(update))
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quitter T-ranslate", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    @objc private func update() { UpdateController.shared.checkAndOffer() }

    @objc private func capture() {
        guard !selecting else { return }
        guard CGPreflightScreenCaptureAccess() else { return askPermission() }
        selecting = true
        ResultPanel.close()
        Task {
            defer { selecting = false }
            do {
                if let c = try await ScreenSelection().run() { ResultPanel.show(c) }
            } catch let e as SCStreamError where e.code == .userDeclined {
                // L'autorisation semble active mais vise une ancienne version de l'app : on repart de zéro.
                resetPermission()
                askPermission()
            } catch {
                NSApp.activate()
                NSAlert(error: error).runModal()
            }
        }
    }

    private func askPermission() {
        // Le premier appel affiche la demande de macOS et ajoute l'app à la liste des réglages.
        CGRequestScreenCaptureAccess()
        let a = NSAlert()
        a.messageText = "Autorisez l'enregistrement de l'écran"
        a.informativeText = "T-ranslate en a besoin pour lire la zone choisie. Activez T-ranslate dans Réglages Système › Confidentialité et sécurité, puis relancez l'app. Les captures restent sur ce Mac."
        a.addButton(withTitle: "Ouvrir les réglages")
        a.addButton(withTitle: "Annuler")
        NSApp.activate()
        if a.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }

    @objc private func openSettings() {
        if settings == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(recorder: recorder)))
            w.title = "Réglages de T-ranslate"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            settings = w
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    func windowDidResignKey(_ n: Notification) { recorder.stop() }
}

MainActor.assumeIsolated {
    let delegate = AppDelegate()
    let app = NSApplication.shared
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
