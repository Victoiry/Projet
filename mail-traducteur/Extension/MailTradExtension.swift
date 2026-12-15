import Foundation
import MailKit

@objc(MailTradExtension)
@MainActor
final class MailTradExtension: NSObject, MEExtension, MEMessageSecurityHandler {
    private let bridge = Bridge(extensionProcess: true)
    private let core = try? MailCore()

    override init() { super.init() }

    func handlerForMessageSecurity() -> any MEMessageSecurityHandler { self }

    /// Mail demande ce décodage à l'ouverture du message. Même lorsqu'aucune
    /// traduction n'existe encore, on renvoie une copie inchangée accompagnée
    /// du bandeau MailTrad : c'est ce qui rend le bouton « Traduire » visible.
    func decodedMessage(forMessageData data: Data) -> MEDecodedMessage? {
        guard !data.isEmpty, data.count <= 10 * 1024 * 1024, let core else { return nil }
        let key = MailCore.key(data)
        let settings = bridge.settings()
        guard let analysis = try? core.analyze(data, subject: settings.translateSubject),
              analysis.eligible else { return nil }

        bridge.enqueue(data, key: key, analysis: analysis, settings: settings)
        bridge.prune()

        let variant = settings.variant
        let translated = bridge.translated(key, variant: variant)
        let status = bridge.status(key, variant: variant)
        let requested = bridge.manual(key, variant: variant)
        // Une ancienne traduction automatique éventuellement présente dans le
        // cache ne doit plus s'afficher sans action explicite de l'utilisateur.
        let hasTranslation = requested && translated != nil
        let original = hasTranslation && bridge.originalView(key, variant: variant)
        let selected: Data
        if hasTranslation, let translated {
            selected = original ? data : translated
        } else {
            selected = data
        }

        let context = try? JSONEncoder().encode(
            BannerContext(key: key, target: settings.target, variant: variant)
        )
        let security = MEMessageSecurityInformation(
            signers: [], isEncrypted: false, signingError: nil, encryptionError: nil
        )
        let banner = makeBanner(
            settings: settings,
            status: status,
            hasTranslation: hasTranslation,
            original: original,
            pending: requested
        )
        return MEDecodedMessage(
            data: selected,
            securityInformation: security,
            context: context,
            banner: banner
        )
    }

    private func makeBanner(
        settings: Settings,
        status: TranslationStatus?,
        hasTranslation: Bool,
        original: Bool,
        pending: Bool
    ) -> MEDecodedMessageBanner {
        if hasTranslation {
            let partial = (status?.translated ?? 0) < (status?.total ?? 0)
            let title = original
                ? "Original affiché • MailTrad"
                : (partial
                    ? "Traduction partielle en \(settings.targetLabel) • MailTrad"
                    : "Traduit en \(settings.targetLabel) • MailTrad")
            return MEDecodedMessageBanner(
                title: title,
                primaryActionTitle: original ? "Afficher la traduction" : "Afficher l’original",
                dismissable: false
            )
        }
        if let status, status.state == "error" {
            return MEDecodedMessageBanner(
                title: "Traduction impossible • MailTrad",
                primaryActionTitle: "Réessayer",
                dismissable: false
            )
        }
        if let status, status.state == "same" {
            return MEDecodedMessageBanner(
                title: "Ce message est déjà en \(settings.targetLabel.lowercased()) • MailTrad",
                primaryActionTitle: "Traduire",
                dismissable: false
            )
        }
        return MEDecodedMessageBanner(
            title: pending
                ? "Traduction en cours… • MailTrad"
                : "Traduire en \(settings.targetLabel.lowercased()) • MailTrad",
            primaryActionTitle: "Traduire",
            dismissable: false
        )
    }

    func primaryActionClicked(
        forMessageContext context: Data,
        completionHandler: @escaping (MEExtensionViewController?) -> Void
    ) {
        if let value = try? JSONDecoder().decode(BannerContext.self, from: context),
           Bridge.validKey(value.key), Bridge.validVariant(value.variant) {
            if bridge.translated(value.key, variant: value.variant) != nil {
                bridge.setOriginalView(
                    !bridge.originalView(value.key, variant: value.variant),
                    key: value.key,
                    variant: value.variant
                )
            } else {
                bridge.requestManual(value.key, variant: value.variant)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                MEExtensionManager.reloadVisibleMessages(completionHandler: nil)
            }
        }
        completionHandler(nil)
    }

    func extensionViewController(messageContext: Data) -> MEExtensionViewController? { nil }
    func extensionViewController(signers: [MEMessageSigner]) -> MEExtensionViewController? { nil }

    func getEncodingStatus(
        for message: MEMessage,
        composeContext: MEComposeContext,
        completionHandler: @escaping @Sendable (MEOutgoingMessageEncodingStatus) -> Void
    ) {
        completionHandler(MEOutgoingMessageEncodingStatus(
            canSign: false,
            canEncrypt: false,
            securityError: nil,
            addressesFailingEncryption: []
        ))
    }

    func encode(
        _ message: MEMessage,
        composeContext: MEComposeContext,
        completionHandler: @escaping @Sendable (MEMessageEncodingResult) -> Void
    ) {
        completionHandler(MEMessageEncodingResult(
            encodedMessage: nil,
            signingError: nil,
            encryptionError: nil
        ))
    }
}