import SwiftUI
import Translation

/// Réglage unique de MailTrad : la langue dans laquelle traduire les messages.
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

                GroupBox("Langue de traduction") {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Langue cible", selection: languageBinding) {
                            ForEach(Settings.targets, id: \.code) { item in
                                Text(item.label).tag(item.code)
                            }
                        }
                        Text("Ouvrez un message dans Mail, puis cliquez sur « Traduire » dans le bandeau MailTrad.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                }

                GroupBox("Activation dans Mail") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("1. Ouvrez Mail, puis Mail → Réglages → Extensions.")
                        Text("2. Activez « MailTrad ».")
                        Text("3. Ouvrez un message et cliquez sur « Traduire ».")
                        HStack {
                            Button("Ouvrir Mail") { coordinator.openMail() }
                            Spacer()
                        }
                    }
                    .padding(8)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(coordinator.statusText)
                        .lineLimit(3)
                    Text("La traduction reste sur ce Mac. Le message original n’est jamais modifié.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(24)
        }
        .frame(minWidth: 570, minHeight: 430)
        .translationTask(coordinator.configuration) { session in
            await coordinator.translate(using: session)
        }
    }

    private var languageBinding: Binding<String> {
        Binding(
            get: { coordinator.settings.target },
            set: { coordinator.updateTarget($0) }
        )
    }
}