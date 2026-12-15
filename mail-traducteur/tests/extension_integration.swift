import Foundation
import MailKit

@main
@MainActor
struct MailTradExtensionIntegration {
    static func main() async throws {
        guard CommandLine.arguments.count == 2 else {
            throw TestFailure("Usage : MailTradExtensionIntegration <message.eml>")
        }
        let raw = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let bridge = Bridge(extensionProcess: true)
        bridge.clear()
        bridge.publish(Settings())
        let settings = bridge.settings()
        let key = MailCore.key(raw)
        let core = try MailCore()
        let mailExtension = MailTradExtension()

        guard let first = mailExtension.decodedMessage(forMessageData: raw) else {
            throw TestFailure("L’extension a renvoyé nil au premier affichage.")
        }
        guard first.rawData == raw else {
            throw TestFailure("Le message initial a été modifié avant le clic.")
        }
        guard first.banner?.primaryActionTitle == "Traduire" else {
            throw TestFailure("Le bouton Traduire n’est pas proposé à l’ouverture.")
        }
        guard let firstContext = first.context else {
            throw TestFailure("Le contexte du bandeau est absent.")
        }

        var callbackCalled = false
        mailExtension.primaryActionClicked(forMessageContext: firstContext) { controller in
            callbackCalled = true
            guard controller == nil else { return }
        }
        guard callbackCalled else {
            throw TestFailure("Le clic sur Traduire n’a pas appelé le callback.")
        }
        guard bridge.manual(key, variant: settings.variant) else {
            throw TestFailure("Le clic n’a pas créé de demande manuelle.")
        }

        // Remplace uniquement l'appel à Apple Translation, indisponible dans
        // un runner CI. Tout le reste du pipeline est le code de production.
        let analysis = try core.analyze(raw, subject: settings.translateSubject)
        let translatedByID = Dictionary(
            uniqueKeysWithValues: analysis.segments.map { ($0.id, "FR · " + $0.text) }
        )
        let translated = try core.render(raw, translations: translatedByID)
        bridge.storeTranslated(translated, key: key, variant: settings.variant)
        bridge.storeStatus(
            TranslationStatus(
                state: "done",
                target: settings.target,
                date: Date(),
                total: analysis.segments.count,
                translated: analysis.segments.count,
                error: nil
            ),
            key: key,
            variant: settings.variant
        )

        guard let second = mailExtension.decodedMessage(forMessageData: raw) else {
            throw TestFailure("L’extension a renvoyé nil après traduction.")
        }
        guard let secondData = second.rawData,
              secondData == translated, secondData != raw else {
            throw TestFailure("Le message traduit n’est pas celui rendu par le moteur.")
        }
        guard second.banner?.primaryActionTitle == "Afficher l’original" else {
            throw TestFailure("Le bandeau ne permet pas de revenir à l’original.")
        }
        let translatedAnalysis = try core.analyze(
            secondData,
            subject: settings.translateSubject
        )
        guard translatedAnalysis.segments.contains(where: { $0.text.hasPrefix("FR · ") }) else {
            throw TestFailure("Le contenu traduit n’est pas visible dans le MIME.")
        }
        guard let secondContext = second.context else {
            throw TestFailure("Le contexte traduit est absent.")
        }

        mailExtension.primaryActionClicked(forMessageContext: secondContext) { _ in }
        guard let third = mailExtension.decodedMessage(forMessageData: raw) else {
            throw TestFailure("Le retour à l’original a échoué.")
        }
        guard third.rawData == raw else {
            throw TestFailure("Le bouton Afficher l’original n’a pas restauré le message.")
        }
        guard third.banner?.primaryActionTitle == "Afficher la traduction" else {
            throw TestFailure("Le bandeau ne propose pas de réafficher la traduction.")
        }

        bridge.clear()
        print("MailTrad : ouverture → Traduire → traduction → original : OK")
    }
}

private struct TestFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}