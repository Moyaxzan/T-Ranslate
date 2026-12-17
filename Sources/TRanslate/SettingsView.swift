import SwiftUI

struct SettingsView: View {
    @ObservedObject var prefs = Preferences.shared
    @ObservedObject var updates = UpdateController.shared
    @ObservedObject var recorder: ShortcutRecorder

    var body: some View {
        Form {
            Section("Traduction") {
                Picker("Langue source", selection: $prefs.source) {
                    Text("Détection automatique").tag("auto")
                    Divider()
                    languages
                }
                Picker("Langue cible", selection: $prefs.target) { languages }
                LabeledContent("Langues téléchargées") {
                    Button("Gérer…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension")!)
                    }
                }
                Text("Une traduction a besoin des deux langues. Pour en télécharger une seule : Gérer…, puis « Langues de traduction » en bas de la page.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Lisibilité") {
                Picker("Taille minimale du texte", selection: $prefs.minimumFontSize) {
                    Text("Aucune").tag(0)
                    ForEach([9, 10, 11, 12, 13, 14, 16, 18], id: \.self) { Text("\($0) pt").tag($0) }
                }
                Text("Appliquée quand il y a la place, pour ne pas recouvrir le reste de l'image. Sinon, zoomez dans le résultat.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Capture") {
                LabeledContent("Raccourci") {
                    Button(recorder.recording ? "Tapez le raccourci… (Échap pour annuler)" : prefs.shortcut.label) { recorder.toggle() }
                }
                if let e = recorder.error { Text(e).font(.callout).foregroundStyle(.red) }
                LabeledContent("Dossier de sauvegarde") {
                    HStack {
                        Text(prefs.folder.lastPathComponent).foregroundStyle(.secondary).help(prefs.folder.path)
                        Button("Choisir…", action: chooseFolder)
                    }
                }
            }
            Section("Mises à jour") {
                LabeledContent("Version \(updates.version)") {
                    Button("Update") { updates.checkAndOffer() }.disabled(updates.busy || !updates.configured)
                }
                if let s = updates.status { Text(s).font(.callout).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 660)
    }

    private var languages: some View {
        ForEach(prefs.languages, id: \.minimalIdentifier) { Text(Preferences.name($0)).tag($0.minimalIdentifier) }
    }

    private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.directoryURL = prefs.folder
        if p.runModal() == .OK, let url = p.url { prefs.folder = url }
    }
}
