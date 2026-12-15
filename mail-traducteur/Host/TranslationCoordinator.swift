import Foundation
import AppKit
import Combine
import MailKit
import NaturalLanguage
import ServiceManagement
import Translation

@MainActor
final class TranslationCoordinator: ObservableObject {
    @Published var settings: Settings
    @Published var configuration: TranslationSession.Configuration? = nil
    @Published var statusText = "Prêt. Ouvrez un mail dans Mail."
    @Published var lastSubject = "Aucun mail en cours"
    @Published var busy = false
    @Published private(set) var launchAtLogin = false
    @Published var loginStatus = ""

    let bridge = Bridge(extensionProcess: false)
    private let core = try? MailCore()
    private var timer: Timer?
    private var active: TranslationRequest?
    private var session: TranslationSession?
    private var lastPrune = Date.distantPast
    private var started = false
    private var preparing = false
    private var operationID: UUID?

    init() {
        let defaults = UserDefaults.standard
        let saved = Settings(automatic: defaults.object(forKey: "automatic") as? Bool ?? true,
                             target: defaults.string(forKey: "target") ?? "fr",
                             translateSubject: defaults.object(forKey: "translateSubject") as? Bool ?? true,
                             source: defaults.string(forKey: "source") ?? "auto")
        settings = saved.safe
        refreshLoginStatus()
    }

    func start() {
        guard !started else { return }
        started = true
        persist()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.reloadMail() }
        scan()
    }

    func update(_ settings: Settings) {
        let next = settings.safe
        if next.variant != self.settings.variant && (active != nil || preparing) { stop(report: false) }
        self.settings = next
        persist()
        statusText = self.settings.automatic ? "Traduction automatique activée." : "Traduction manuelle activée."
        reloadMail()
        scan()
    }

    private func persist() {
        let defaults = UserDefaults.standard
        defaults.set(settings.automatic, forKey: "automatic")
        defaults.set(settings.target, forKey: "target")
        defaults.set(settings.translateSubject, forKey: "translateSubject")
        defaults.set(settings.source, forKey: "source")
        bridge.publish(settings)
    }

    func scan() {
        if Date().timeIntervalSince(lastPrune) > 60 { bridge.prune(); lastPrune = Date() }
        if let last = bridge.last() { lastSubject = last.subject.isEmpty ? "(Sans objet)" : last.subject }
        guard active == nil, !preparing else { return }
        guard let request = bridge.requests().first(where: { request in
            guard request.variant == settings.variant, request.version == 1, bridge.status(request.key, variant: request.variant) == nil else { return false }
            guard bridge.original(request.key) != nil else { return false }
            return settings.automatic || bridge.manual(request.key, variant: request.variant)
        }) else { return }
        let source = detectSource(request)
        if let source, sameLanguage(source, settings.target) {
            bridge.storeStatus(TranslationStatus(state: "same", target: settings.target, date: Date(), total: request.segments.count, translated: 0, error: nil), key: request.key, variant: request.variant)
            statusText = "Ce message est déjà en \(settings.targetLabel.lowercased())."
            return
        }
        active = request
        operationID = UUID()
        busy = true
        statusText = "Traduction en cours…"
        let sourceLanguage = source.map { Locale.Language(identifier: $0) }
        let targetLanguage = Locale.Language(identifier: settings.target)
        if var existing = configuration, existing.source == sourceLanguage && existing.target == targetLanguage {
            existing.invalidate(); configuration = existing
        } else {
            configuration = .init(source: sourceLanguage, target: targetLanguage)
        }
    }

    private func detectSource(_ request: TranslationRequest) -> String? {
        if settings.source != "auto" { return settings.source }
        let hints = request.hint.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && $0.lowercased() != "und" }
        if let hint = hints.first, hint.range(of: "^[A-Za-z]{2,3}(?:[-_][A-Za-z0-9]{2,8})*$", options: .regularExpression) != nil,
           hints.allSatisfy({ normalize($0) == normalize(hint) }) { return normalize(hint) }
        let sample = request.sample.trimmingCharacters(in: .whitespacesAndNewlines)
        if sample.unicodeScalars.filter({ CharacterSet.letters.contains($0) }).count >= 20 {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(sample)
            if let language = recognizer.dominantLanguage, (recognizer.languageHypotheses(withMaximum: 1)[language] ?? 0) >= 0.55 { return normalize(language.rawValue) }
        }
        return nil
    }

    private func normalize(_ code: String) -> String {
        let lower = code.lowercased()
        if lower.hasPrefix("zh-hant") || lower == "zh-tw" || lower == "zh-hk" || lower == "zh-mo" { return "zh-Hant" }
        if lower.hasPrefix("zh") { return "zh-Hans" }
        return String(lower.split(separator: "-").first ?? Substring(lower))
    }

    private func sameLanguage(_ source: String, _ target: String) -> Bool {
        if source.lowercased().hasPrefix("zh") || target.lowercased().hasPrefix("zh") { return normalize(source) == normalize(target) }
        return normalize(source) == normalize(target)
    }

    func translate(using session: TranslationSession) async {
        guard let id = operationID else { return }
        self.session = session
        defer {
            if operationID == id {
                finish(id)
                if !Task.isCancelled { scan() }
            }
        }
        if preparing {
            do { try await session.prepareTranslation(); if operationID == id { statusText = "Les langues Apple sont prêtes." } }
            catch { if operationID == id && !Task.isCancelled { statusText = "Préparation interrompue : \(error.localizedDescription)" } }
            return
        }
        guard let request = active else { return }
        do {
            var seen = Set<String>()
            let unique = request.segments.map(\.text).filter { seen.insert($0).inserted }
            var values: [String: String] = [:]
            for start in stride(from: 0, to: unique.count, by: 20) {
                try Task.checkCancellation()
                let chunk = Array(unique[start..<min(start + 20, unique.count)])
                let requests = chunk.enumerated().map { index, text in
                    TranslationSession.Request(sourceText: text, clientIdentifier: String(start + index))
                }
                let responses: [TranslationSession.Response]
                do { responses = try await session.translations(from: requests) }
                catch {
                    if Task.isCancelled || operationID != id { return }
                    if values.isEmpty { throw error }
                    break
                }
                for response in responses {
                    if let id = response.clientIdentifier, let index = Int(id), index >= start, index < min(start + 20, unique.count) {
                        if !response.targetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { values[unique[index]] = response.targetText }
                    } else if chunk.contains(response.sourceText), !response.targetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        values[response.sourceText] = response.targetText
                    }
                }
            }
            guard operationID == id, active?.key == request.key, active?.variant == request.variant else { return }
            let translations = Dictionary(uniqueKeysWithValues: request.segments.compactMap { segment -> (String, String)? in
                guard let translated = values[segment.text] else { return nil }
                return (segment.id, translated)
            })
            guard !translations.isEmpty else { throw TranslationFailure.empty }
            guard let raw = bridge.original(request.key), let core else { throw TranslationFailure.sourceMissing }
            let output = try core.render(raw, translations: translations)
            if output == raw && translations.values.allSatisfy({ value in request.segments.contains(where: { $0.text == value }) }) {
                bridge.storeStatus(TranslationStatus(state: "same", target: request.target, date: Date(), total: request.segments.count, translated: 0, error: nil), key: request.key, variant: request.variant)
                statusText = "Ce message est déjà en \(settings.targetLabel.lowercased())."
            } else {
                bridge.storeTranslated(output, key: request.key, variant: request.variant)
                let partial = translations.count < request.segments.count
                bridge.storeStatus(TranslationStatus(state: partial ? "partial" : "done", target: request.target, date: Date(), total: request.segments.count, translated: translations.count, error: nil), key: request.key, variant: request.variant)
                statusText = partial ? "Traduction partielle : les passages non traduits restent dans l’original." : "Traduction terminée."
                reloadMail()
            }
        } catch {
            guard operationID == id, !Task.isCancelled, active?.key == request.key, active?.variant == request.variant else { return }
            let message = (error as? TranslationFailure)?.localizedDescription ?? error.localizedDescription
            bridge.storeStatus(TranslationStatus(state: "error", target: request.target, date: Date(), total: request.segments.count, translated: 0, error: message), key: request.key, variant: request.variant)
            statusText = "Traduction indisponible : l’original est conservé. \(message)"
        }
    }

    private func finish(_ id: UUID) {
        guard operationID == id else { return }
        operationID = nil
        active = nil
        session = nil
        preparing = false
        busy = false
    }

    func toggleLast() {
        guard let last = bridge.last() else { statusText = "Ouvrez d’abord un message dans Mail."; return }
        toggle(key: last.key, variant: settings.variant)
    }

    func toggle(key: String, variant: String) {
        guard Bridge.validKey(key), Bridge.validVariant(variant) else { return }
        if bridge.translated(key, variant: variant) != nil {
            bridge.setOriginalView(!bridge.originalView(key, variant: variant), key: key, variant: variant)
            statusText = bridge.originalView(key, variant: variant) ? "Original affiché." : "Traduction affichée."
            reloadMail()
        } else if let raw = bridge.original(key), let core, let analysis = try? core.analyze(raw, subject: settings.translateSubject) {
            bridge.enqueue(raw, key: key, analysis: analysis, settings: settings)
            bridge.requestManual(key, variant: settings.variant)
            statusText = "Traduction demandée…"
            scan()
        } else {
            statusText = "Ce message n’est plus dans le cache. Rouvrez-le dans Mail."
        }
    }

    func retryLast() {
        guard active == nil, !preparing else { statusText = "Une opération est déjà en cours."; return }
        guard let last = bridge.last() else { statusText = "Aucun message à réessayer."; return }
        guard let raw = bridge.original(last.key), let core, let analysis = try? core.analyze(raw, subject: settings.translateSubject) else { statusText = "Rouvrez le message dans Mail pour réessayer."; return }
        bridge.enqueue(raw, key: last.key, analysis: analysis, settings: settings)
        bridge.requestManual(last.key, variant: settings.variant)
        statusText = "Nouvel essai en cours…"
        scan()
    }

    func prepareLanguages() {
        guard active == nil, !preparing else { statusText = "Attendez la fin de l’opération en cours."; return }
        let source = settings.source == "auto" ? (settings.target == "en" ? "fr" : "en") : settings.source
        guard !sameLanguage(source, settings.target) else { statusText = "Choisissez une langue source différente de la cible pour préparer les langues."; return }
        preparing = true
        operationID = UUID()
        busy = true
        statusText = "Préparation des langues Apple…"
        let sourceLanguage = Locale.Language(identifier: source)
        let targetLanguage = Locale.Language(identifier: settings.target)
        if var existing = configuration, existing.source == sourceLanguage && existing.target == targetLanguage {
            existing.invalidate(); configuration = existing
        } else { configuration = .init(source: sourceLanguage, target: targetLanguage) }
    }

    func clearCache() {
        if active != nil || preparing { cancel() }
        bridge.clear()
        lastSubject = "Aucun mail en cours"
        statusText = "Cache local vidé."
        reloadMail()
    }

    func cancel() {
        stop(report: true)
        statusText = "Traduction annulée. L’original est conservé."
    }

    private func stop(report: Bool) {
        #if compiler(>=6.2)
        if #available(macOS 26, *) { session?.cancel() }
        #endif
        operationID = nil
        configuration = nil
        if report, let active {
            bridge.storeStatus(TranslationStatus(state: "error", target: active.target, date: Date(), total: active.segments.count, translated: 0, error: "Annulé"), key: active.key, variant: active.variant)
        }
        active = nil
        session = nil
        preparing = false
        busy = false
    }

    func reloadMail() {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.mail").isEmpty else { return }
        MEExtensionManager.reloadVisibleMessages { [weak self] error in
            guard error != nil else { return }
            Task { @MainActor in self?.statusText = "Mail n’a pas pu être rafraîchi. Rouvrez le message ; la traduction reste en cache." }
        }
    }

    func openMail() {
        let url = URL(fileURLWithPath: "/System/Applications/Mail.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }

    func refreshLoginStatus() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled || status == .requiresApproval
        if status == .requiresApproval {
            loginStatus = "Autorisation en attente : ouvrez Réglages Système → Général → Ouverture pour approuver MailTrad."
        } else if status == .enabled {
            loginStatus = "MailTrad s’ouvrira à la connexion."
        } else if status == .notRegistered || status == .notFound {
            loginStatus = ""
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        let status = SMAppService.mainApp.status
        if (enabled && status == .enabled) || (!enabled && (status == .notRegistered || status == .notFound)) {
            refreshLoginStatus(); return
        }
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            refreshLoginStatus()
            if !enabled { loginStatus = "Ouverture à la connexion désactivée." }
        } catch {
            refreshLoginStatus()
            loginStatus = "Impossible de modifier le démarrage : installez MailTrad dans /Applications puis réessayez."
        }
    }
}

private enum TranslationFailure: LocalizedError {
    case empty
    case sourceMissing

    var errorDescription: String? {
        switch self {
        case .empty: return "Apple n’a renvoyé aucun texte traduit."
        case .sourceMissing: return "Le message n’est plus dans le cache. Rouvrez-le dans Mail."
        }
    }
}
