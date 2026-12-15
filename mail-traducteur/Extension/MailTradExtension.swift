import Foundation
import MailKit

@objc(MailTradExtension)
@MainActor
final class MailTradExtension: NSObject, MEExtension, MEMessageSecurityHandler {
    private let bridge = Bridge(extensionProcess: true)
    private let core = try? MailCore()

    override init() { super.init() }

    func handlerForMessageSecurity() -> any MEMessageSecurityHandler { self }

    func decodedMessage(forMessageData data: Data) -> MEDecodedMessage? {
        guard !data.isEmpty, data.count <= 10 * 1024 * 1024, let core else { return nil }
        let key = MailCore.key(data)
        let settings = bridge.settings()
        guard let analysis = try? core.analyze(data, subject: settings.translateSubject), analysis.eligible else { return nil }
        bridge.enqueue(data, key: key, analysis: analysis, settings: settings)
        bridge.prune()
        guard let translated = bridge.translated(key, variant: settings.variant) else { return nil }
        let original = bridge.originalView(key, variant: settings.variant)
        let status = bridge.status(key, variant: settings.variant)
        let partial = (status?.translated ?? 0) < (status?.total ?? 0)
        let selected = original ? data : translated
        let display = (try? core.controls(selected, key: key, variant: settings.variant, targetLabel: settings.targetLabel,
                                          original: original, partial: partial)) ?? selected
        let context = try? JSONEncoder().encode(BannerContext(key: key, target: settings.target, variant: settings.variant))
        let security = MEMessageSecurityInformation(signers: [], isEncrypted: false, signingError: nil, encryptionError: nil)
        var banner: MEDecodedMessageBanner?
        if !analysis.hasHTML {
            let title = original ? "Original affiché • MailTrad" : (partial ? "Traduction partielle en \(settings.targetLabel) • MailTrad" : "Traduit en \(settings.targetLabel) • MailTrad")
            banner = MEDecodedMessageBanner(title: title, primaryActionTitle: original ? "Afficher la traduction" : "Afficher l’original", dismissable: false)
        }
        return MEDecodedMessage(data: display, securityInformation: security, context: context, banner: banner)
    }

    func primaryActionClicked(forMessageContext context: Data, completionHandler: @escaping (MEExtensionViewController?) -> Void) {
        if let value = try? JSONDecoder().decode(BannerContext.self, from: context),
           Bridge.validKey(value.key), Bridge.validVariant(value.variant) {
            if bridge.translated(value.key, variant: value.variant) != nil {
                bridge.setOriginalView(!bridge.originalView(value.key, variant: value.variant), key: value.key, variant: value.variant)
            } else {
                bridge.requestManual(value.key, variant: value.variant)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { MEExtensionManager.reloadVisibleMessages(completionHandler: nil) }
        }
        completionHandler(nil)
    }

    func extensionViewController(messageContext: Data) -> MEExtensionViewController? { nil }
    func extensionViewController(signers: [MEMessageSigner]) -> MEExtensionViewController? { nil }

    func getEncodingStatus(for message: MEMessage, composeContext: MEComposeContext, completionHandler: @escaping @Sendable (MEOutgoingMessageEncodingStatus) -> Void) {
        completionHandler(MEOutgoingMessageEncodingStatus(canSign: false, canEncrypt: false, securityError: nil, addressesFailingEncryption: []))
    }

    func encode(_ message: MEMessage, composeContext: MEComposeContext, completionHandler: @escaping @Sendable (MEMessageEncodingResult) -> Void) {
        completionHandler(MEMessageEncodingResult(encodedMessage: nil, signingError: nil, encryptionError: nil))
    }
}
