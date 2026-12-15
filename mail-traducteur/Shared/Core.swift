import Foundation
import JavaScriptCore
import CryptoKit

struct Segment: Codable, Equatable {
    let id: String
    let kind: String
    let text: String
}

struct Analysis: Codable {
    let version: Int
    let protected: Bool
    let reason: String
    let segments: [Segment]
    let sample: String
    let hint: String
    let subject: String
    let hasHTML: Bool

    var eligible: Bool { !protected && reason.isEmpty && !segments.isEmpty }
}

enum CoreError: LocalizedError {
    case resourceMissing
    case javascript(String)
    case invalidResult

    var errorDescription: String? {
        switch self {
        case .resourceMissing: return "Le moteur de mise en forme est introuvable."
        case .javascript(let message): return "Le moteur de mise en forme a échoué : \(message)"
        case .invalidResult: return "Le moteur de mise en forme a renvoyé un résultat invalide."
        }
    }
}

final class MailCore {
    private let context: JSContext
    private let lock = NSLock()

    init() throws {
        guard let url = Bundle.main.url(forResource: "mailtrad-core", withExtension: "js") else { throw CoreError.resourceMissing }
        let source = try String(contentsOf: url, encoding: .utf8)
        guard let context = JSContext() else { throw CoreError.javascript("JavaScriptCore indisponible") }
        self.context = context
        var initializationError: String?
        context.exceptionHandler = { _, exception in initializationError = exception?.toString() ?? "erreur inconnue" }
        context.evaluateScript(source)
        if let message = initializationError ?? context.exception?.toString() { throw CoreError.javascript(message) }
        guard let api = context.objectForKeyedSubscript("MailTradCore"), !api.isUndefined, !api.isNull else { throw CoreError.resourceMissing }
    }

    func analyze(_ data: Data, subject: Bool) throws -> Analysis {
        lock.lock(); defer { lock.unlock() }
        let options = try JSONEncoder().encode(["subject": subject])
        guard let optionsString = String(data: options, encoding: .utf8),
              let result = try call("analyzeJSON", [data.base64EncodedString(), optionsString]),
              let json = result.data(using: .utf8) else { throw CoreError.invalidResult }
        return try JSONDecoder().decode(Analysis.self, from: json)
    }

    func render(_ data: Data, translations: [String: String]) throws -> Data {
        lock.lock(); defer { lock.unlock() }
        let json = try JSONEncoder().encode(translations)
        guard let jsonString = String(data: json, encoding: .utf8),
              let result = try call("render", [data.base64EncodedString(), jsonString]),
              let output = Data(base64Encoded: result) else { throw CoreError.invalidResult }
        return output
    }

    func controls(_ data: Data, key: String, variant: String, targetLabel: String, original: Bool, partial: Bool) throws -> Data {
        lock.lock(); defer { lock.unlock() }
        let options: [String: Any] = ["key": key, "variant": variant, "targetLabel": targetLabel, "original": original, "partial": partial]
        let json = try JSONSerialization.data(withJSONObject: options)
        guard let jsonString = String(data: json, encoding: .utf8),
              let result = try call("controls", [data.base64EncodedString(), jsonString]),
              let output = Data(base64Encoded: result) else { throw CoreError.invalidResult }
        return output
    }

    private func call(_ name: String, _ arguments: [Any]) throws -> String? {
        context.exception = nil
        let result = context.objectForKeyedSubscript("MailTradCore")?.objectForKeyedSubscript(name)?.call(withArguments: arguments)
        if let exception = context.exception { throw CoreError.javascript(exception.toString() ?? "erreur inconnue") }
        return result?.isString == true ? result?.toString() : nil
    }

    static func key(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
