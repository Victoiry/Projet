import AppKit
import Combine
import Foundation
import MailKit
import NaturalLanguage
import Translation

/// Coordonne la traduction à la demande entre l'extension MailKit et
/// Translation.framework. Seuls les messages pour lesquels l'utilisateur a
/// cliqué sur « Traduire » sont traités.
@MainActor
final class TranslationCoordinator: ObservableObject {
    @Published var settings: Settings
    @Published var configuration: TranslationSession.Configuration?
    @Published var statusText = "Prêt. Ouvrez un mail dans Mail."
    @Published private(set) var busy = false

    let bridge = Bridge(extensionProcess: false)
    private let core = try? MailCore()
    private var timer: Timer?
    private var active: TranslationRequest?
    private var session: TranslationSession?
    private var lastPrune = Date.distantPast
    private var started = false
    private var operationID: UUID?

    init() {
        settings = Settings(
            target: UserDefaults.standard.string(forKey: "target") ?? "fr"
        ).safe
    }

    func start() {
        guard !started else { return }
        started = true
        settings.automatic = false
        persist()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.reloadMail()
        }
        scan()
    }

    func updateTarget(_ target: String) {
        guard settings.target != target else { return }
        if active != nil { stop(report: false) }
        settings.target = target
        settings = settings.safe
        persist()
        statusText = "Les prochains mails seront traduits en \(settings.targetLabel.lowercased())."
        reloadMail()
    }

    private func persist() {
        let defaults = UserDefaults.standard
        defaults.set(false, forKey: "automatic")
        defaults.set(settings.target, forKey: "target")
        defaults.set(true, forKey: "translateSubject")
        defaults.set("auto", forKey: "source")
        bridge.publish(settings)
    }

    func scan() {
        if Date().timeIntervalSince(lastPrune) > 60 {
            bridge.prune()
            lastPrune = Date()
        }
        guard active == nil else { return }
        guard let request = bridge.requests().first(where: { request in
            request.variant == settings.variant
                && request.version == Bridge.requestVersion
                && bridge.status(request.key, variant: request.variant) == nil
                && bridge.original(request.key) != nil
                && bridge.manual(request.key, variant: request.variant)
        }) else { return }

        let source = detectSource(request)
        if let source, sameLanguage(source, settings.target) {
            bridge.storeStatus(
                TranslationStatus(
                    state: "same",
                    target: settings.target,
                    date: Date(),
                    total: request.segments.count,
                    translated: 0,
                    error: nil
                ),
                key: request.key,
                variant: request.variant
            )
            statusText = "Ce message est déjà en \(settings.targetLabel.lowercased())."
            reloadMail()
            return
        }

        active = request
        operationID = UUID()
        busy = true
        statusText = "Traduction en cours…"
        let sourceLanguage = source.map { Locale.Language(identifier: $0) }
        let targetLanguage = Locale.Language(identifier: settings.target)
        if var existing = configuration,
           existing.source == sourceLanguage,
           existing.target == targetLanguage {
            existing.invalidate()
            configuration = existing
        } else {
            configuration = .init(source: sourceLanguage, target: targetLanguage)
        }
    }

    private func detectSource(_ request: TranslationRequest) -> String? {
        let hints = request.hint
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.lowercased() != "und" }
        if let hint = hints.first,
           hint.range(
            of: "^[A-Za-z]{2,3}(?:[-_][A-Za-z0-9]{2,8})*$",
            options: .regularExpression
           ) != nil,
           hints.allSatisfy({ normalize($0) == normalize(hint) }) {
            return normalize(hint)
        }
        let sample = request.sample.trimmingCharacters(in: .whitespacesAndNewlines)
        guard sample.unicodeScalars.filter({ CharacterSet.letters.contains($0) }).count >= 20 else {
            return nil
        }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        if let language = recognizer.dominantLanguage,
           (recognizer.languageHypotheses(withMaximum: 1)[language] ?? 0) >= 0.55 {
            return normalize(language.rawValue)
        }
        return nil
    }

    private func normalize(_ code: String) -> String {
        let lower = code.lowercased()
        if lower.hasPrefix("zh-hant") || ["zh-tw", "zh-hk", "zh-mo"].contains(lower) {
            return "zh-Hant"
        }
        if lower.hasPrefix("zh") { return "zh-Hans" }
        return String(lower.split(separator: "-").first ?? Substring(lower))
    }

    private func sameLanguage(_ source: String, _ target: String) -> Bool {
        normalize(source) == normalize(target)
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
        guard let request = active else { return }
        do {
            var seen = Set<String>()
            let unique = request.segments.map(\.text).filter { seen.insert($0).inserted }
            var values: [String: String] = [:]
            for start in stride(from: 0, to: unique.count, by: 20) {
                try Task.checkCancellation()
                let end = min(start + 20, unique.count)
                let chunk = Array(unique[start..<end])
                let requests = chunk.enumerated().map { index, text in
                    TranslationSession.Request(
                        sourceText: text,
                        clientIdentifier: String(start + index)
                    )
                }
                let responses: [TranslationSession.Response]
                do {
                    responses = try await session.translations(from: requests)
                } catch {
                    if Task.isCancelled || operationID != id { return }
                    if values.isEmpty { throw error }
                    break
                }
                for response in responses {
                    guard !response.targetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        continue
                    }
                    if let identifier = response.clientIdentifier,
                       let index = Int(identifier),
                       index >= start, index < end {
                        values[unique[index]] = response.targetText
                    } else if chunk.contains(response.sourceText) {
                        values[response.sourceText] = response.targetText
                    }
                }
            }

            guard operationID == id,
                  active?.key == request.key,
                  active?.variant == request.variant else { return }
            let translations = Dictionary(
                uniqueKeysWithValues: request.segments.compactMap { segment -> (String, String)? in
                    guard let translated = values[segment.text] else { return nil }
                    return (segment.id, translated)
                }
            )
            guard !translations.isEmpty else { throw TranslationFailure.empty }
            guard let raw = bridge.original(request.key), let core else {
                throw TranslationFailure.sourceMissing
            }
            let output = try core.render(raw, translations: translations)
            if output == raw {
                bridge.storeStatus(
                    TranslationStatus(
                        state: "same",
                        target: request.target,
                        date: Date(),
                        total: request.segments.count,
                        translated: 0,
                        error: nil
                    ),
                    key: request.key,
                    variant: request.variant
                )
                statusText = "Ce message est déjà en \(settings.targetLabel.lowercased())."
            } else {
                bridge.storeTranslated(output, key: request.key, variant: request.variant)
                let partial = translations.count < request.segments.count
                bridge.storeStatus(
                    TranslationStatus(
                        state: partial ? "partial" : "done",
                        target: request.target,
                        date: Date(),
                        total: request.segments.count,
                        translated: translations.count,
                        error: nil
                    ),
                    key: request.key,
                    variant: request.variant
                )
                statusText = partial
                    ? "Traduction partielle : les passages non traduits restent dans l’original."
                    : "Traduction terminée."
            }
            reloadMail()
        } catch {
            guard operationID == id, !Task.isCancelled,
                  active?.key == request.key,
                  active?.variant == request.variant else { return }
            let message = (error as? TranslationFailure)?.localizedDescription
                ?? error.localizedDescription
            bridge.storeStatus(
                TranslationStatus(
                    state: "error",
                    target: request.target,
                    date: Date(),
                    total: request.segments.count,
                    translated: 0,
                    error: message
                ),
                key: request.key,
                variant: request.variant
            )
            statusText = "Traduction indisponible : l’original est conservé. \(message)"
            reloadMail()
        }
    }

    private func finish(_ id: UUID) {
        guard operationID == id else { return }
        operationID = nil
        active = nil
        session = nil
        busy = false
    }

    private func stop(report: Bool) {
        #if compiler(>=6.2)
        if #available(macOS 26, *) { session?.cancel() }
        #endif
        operationID = nil
        configuration = nil
        if report, let active {
            bridge.storeStatus(
                TranslationStatus(
                    state: "error",
                    target: active.target,
                    date: Date(),
                    total: active.segments.count,
                    translated: 0,
                    error: "Annulé"
                ),
                key: active.key,
                variant: active.variant
            )
        }
        active = nil
        session = nil
        busy = false
    }

    func toggle(key: String, variant: String) {
        guard Bridge.validKey(key), Bridge.validVariant(variant) else { return }
        bridge.setOriginalView(
            !bridge.originalView(key, variant: variant),
            key: key,
            variant: variant
        )
        reloadMail()
    }

    func reloadMail() {
        guard !NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.mail"
        ).isEmpty else { return }
        MEExtensionManager.reloadVisibleMessages { [weak self] error in
            guard error != nil else { return }
            Task { @MainActor in
                self?.statusText = "Mail n’a pas pu être rafraîchi. Rouvrez le message ; la traduction reste en cache."
            }
        }
    }

    func openMail() {
        let url = URL(fileURLWithPath: "/System/Applications/Mail.app")
        NSWorkspace.shared.openApplication(
            at: url,
            configuration: NSWorkspace.OpenConfiguration()
        ) { _, _ in }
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