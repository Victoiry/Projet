import SwiftUI
import Translation

struct SettingsView: View {
    @ObservedObject var coordinator: TranslationCoordinator

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 14) {
                    Image(systemName: "envelope.badge")
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("MailTrad").font(.largeTitle.bold())
                        Text("La traduction dans Apple Mail, sans perdre la mise en forme.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                GroupBox("Traduction") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Traduire automatiquement les mails étrangers", isOn: binding(\.automatic))
                        Picker("Langue cible", selection: binding(\.target)) {
                            ForEach(Settings.targets, id: \.code) { item in Text(item.label).tag(item.code) }
                        }
                        Picker("Langue source", selection: binding(\.source)) {
                            Text("Détection automatique").tag("auto")
                            ForEach(Settings.targets, id: \.code) { item in Text(item.label).tag(item.code) }
                        }
                        Toggle("Traduire aussi l’objet quand Mail le permet", isOn: binding(\.translateSubject))
                        Text("Les langues sont téléchargées par Apple si nécessaire. Aucun service tiers ni clé API.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(8)
                }

                GroupBox("Activation dans Mail") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("1. Ouvrez Mail, puis Mail → Réglages → Extensions.")
                        Text("2. Activez « MailTrad » et rouvrez le message si nécessaire.")
                        Text("3. Le bouton « Afficher l’original » est disponible dans les mails HTML traduits.")
                        HStack {
                            Button("Ouvrir Mail") { coordinator.openMail() }
                            Button("Préparer les langues Apple") { coordinator.prepareLanguages() }
                                .disabled(coordinator.busy)
                            Spacer()
                        }
                    }
                    .padding(8)
                }

                GroupBox("État") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(coordinator.statusText).lineLimit(3)
                        Text("Dernier message : \(coordinator.lastSubject)").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        HStack {
                            Button("Original / traduction") { coordinator.toggleLast() }
                            Button("Réessayer") { coordinator.retryLast() }
                            Button("Vider le cache") { coordinator.clearCache() }
                            if coordinator.busy { Button("Annuler") { coordinator.cancel() } }
                            Spacer()
                        }
                    }
                    .padding(8)
                }

                Toggle("Ouvrir MailTrad à la connexion", isOn: Binding(get: { coordinator.launchAtLogin }, set: { coordinator.setLaunchAtLogin($0) }))
                if !coordinator.loginStatus.isEmpty { Text(coordinator.loginStatus).font(.caption).foregroundStyle(.secondary) }
                Text("L’original reste dans votre boîte mail. Les images, liens et pièces jointes ne sont pas modifiés. Les messages signés ou chiffrés sont laissés intacts.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .frame(minWidth: 570, minHeight: 590)
        .onAppear { coordinator.refreshLoginStatus() }
        .translationTask(coordinator.configuration) { session in await coordinator.translate(using: session) }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { coordinator.settings[keyPath: keyPath] }, set: { value in
            var next = coordinator.settings
            next[keyPath: keyPath] = value
            coordinator.update(next)
        })
    }
}
