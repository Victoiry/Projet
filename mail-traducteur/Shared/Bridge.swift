import Foundation

struct LanguageOption: Identifiable {
    let code: String
    let label: String
    var id: String { code }
}

struct Settings: Codable, Equatable {
    var automatic: Bool = false
    var target: String = "fr"
    var translateSubject: Bool = true
    var source: String = "auto"

    static let targets: [LanguageOption] = [
        .init(code: "fr", label: "Français"), .init(code: "en", label: "Anglais"), .init(code: "es", label: "Espagnol"), .init(code: "de", label: "Allemand"),
        .init(code: "it", label: "Italien"), .init(code: "pt", label: "Portugais"), .init(code: "nl", label: "Néerlandais"), .init(code: "ja", label: "Japonais"),
        .init(code: "ko", label: "Coréen"), .init(code: "zh-Hans", label: "Chinois simplifié"), .init(code: "zh-Hant", label: "Chinois traditionnel"),
        .init(code: "ar", label: "Arabe"), .init(code: "ru", label: "Russe"), .init(code: "uk", label: "Ukrainien"), .init(code: "tr", label: "Turc")
    ]

    var variant: String { target + (translateSubject ? "-subject" : "-body") + (source == "auto" ? "" : "-source-" + source) }
    var targetLabel: String { Self.targets.first { $0.code == target }?.label ?? target }

    var safe: Settings {
        var copy = self
        if !Self.targets.contains(where: { $0.code == copy.target }) { copy.target = "fr" }
        if copy.source != "auto" && !Self.targets.contains(where: { $0.code == copy.source }) { copy.source = "auto" }
        return copy
    }
}

struct TranslationRequest: Codable {
    let key: String
    let target: String
    let variant: String
    let created: Date
    let subject: String
    let sample: String
    let hint: String
    let segments: [Segment]
    let version: Int
}

struct TranslationStatus: Codable {
    let state: String
    let target: String
    let date: Date
    let total: Int
    let translated: Int
    let error: String?
}

struct LastMessage: Codable, Equatable {
    let key: String
    let target: String
    let variant: String
    let subject: String
}

struct ViewState: Codable { let original: Bool }
struct BannerContext: Codable { let key: String; let target: String; let variant: String }

final class Bridge {
    static let extensionIdentifier = "com.victoiry.mailtrad.extension"
    static let requestVersion = 1
    static let cacheName = "MailTrad"
    static let maximumMessages = 20
    static let lifetime: TimeInterval = 3600

    let root: URL
    private let fm = FileManager.default

    init(extensionProcess: Bool) {
        if extensionProcess {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches")
            root = caches.appendingPathComponent(Self.cacheName, isDirectory: true)
        } else {
            root = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Containers/\(Self.extensionIdentifier)/Data/Library/Caches/\(Self.cacheName)", isDirectory: true)
        }
    }

    private func directory(_ name: String) -> URL { root.appendingPathComponent(name, isDirectory: true) }
    private func file(_ name: String, _ filename: String) -> URL { directory(name).appendingPathComponent(filename) }
    private func suffix(_ key: String, _ variant: String) -> String { key + "-" + variant }

    private func ensure(_ url: URL) {
        guard !fm.fileExists(atPath: url.path) else { return }
        try? fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private func write(_ data: Data, to url: URL) {
        ensure(url.deletingLastPathComponent())
        do {
            try data.write(to: url, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch { }
    }

    private func encode<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        write(data, to: url)
    }

    private func decode<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    func settings() -> Settings {
        decode(Settings.self, from: root.appendingPathComponent("settings.json"))?.safe ?? Settings()
    }

    func publish(_ settings: Settings) {
        encode(settings.safe, to: root.appendingPathComponent("settings.json"))
    }

    func enqueue(_ data: Data, key: String, analysis: Analysis, settings: Settings) {
        guard Self.validKey(key), analysis.eligible else { return }
        let variant = settings.variant
        let original = file("messages", key + ".eml")
        if !fm.fileExists(atPath: original.path) { write(data, to: original) }
        let requestURL = file("requests", suffix(key, variant) + ".json")
        let existing = decode(TranslationRequest.self, from: requestURL)
        if existing == nil || existing?.version != analysis.version || existing?.segments != analysis.segments {
            let request = TranslationRequest(key: key, target: settings.target, variant: variant, created: Date(), subject: analysis.subject,
                                              sample: analysis.sample, hint: analysis.hint, segments: analysis.segments, version: analysis.version)
            encode(request, to: requestURL)
        }
        let last = LastMessage(key: key, target: settings.target, variant: variant, subject: analysis.subject)
        if self.last() != last { encode(last, to: root.appendingPathComponent("last.json")) }
    }

    func original(_ key: String) -> Data? {
        guard Self.validKey(key) else { return nil }
        return try? Data(contentsOf: file("messages", key + ".eml"))
    }

    func translated(_ key: String, variant: String) -> Data? {
        guard Self.validKey(key), Self.validVariant(variant) else { return nil }
        return try? Data(contentsOf: file("translated", suffix(key, variant) + ".eml"))
    }

    func storeTranslated(_ data: Data, key: String, variant: String) {
        guard Self.validKey(key), Self.validVariant(variant) else { return }
        write(data, to: file("translated", suffix(key, variant) + ".eml"))
    }

    func status(_ key: String, variant: String) -> TranslationStatus? {
        guard Self.validKey(key), Self.validVariant(variant) else { return nil }
        return decode(TranslationStatus.self, from: file("status", suffix(key, variant) + ".json"))
    }

    func storeStatus(_ status: TranslationStatus, key: String, variant: String) {
        guard Self.validKey(key), Self.validVariant(variant) else { return }
        encode(status, to: file("status", suffix(key, variant) + ".json"))
    }

    func originalView(_ key: String, variant: String) -> Bool {
        guard Self.validKey(key), Self.validVariant(variant) else { return false }
        return decode(ViewState.self, from: file("views", suffix(key, variant) + ".json"))?.original ?? false
    }

    func setOriginalView(_ original: Bool, key: String, variant: String) {
        guard Self.validKey(key), Self.validVariant(variant) else { return }
        encode(ViewState(original: original), to: file("views", suffix(key, variant) + ".json"))
    }

    func last() -> LastMessage? { decode(LastMessage.self, from: root.appendingPathComponent("last.json")) }

    func manual(_ key: String, variant: String) -> Bool {
        guard Self.validKey(key), Self.validVariant(variant) else { return false }
        return fm.fileExists(atPath: file("manual", suffix(key, variant)).path)
    }

    func requestManual(_ key: String, variant: String) {
        guard Self.validKey(key), Self.validVariant(variant) else { return }
        let suffix = suffix(key, variant)
        try? fm.removeItem(at: file("status", suffix + ".json"))
        try? fm.removeItem(at: file("translated", suffix + ".eml"))
        try? fm.removeItem(at: file("views", suffix + ".json"))
        let requestURL = file("requests", suffix + ".json")
        if let old = decode(TranslationRequest.self, from: requestURL) {
            let request = TranslationRequest(key: old.key, target: old.target, variant: old.variant, created: Date(), subject: old.subject, sample: old.sample, hint: old.hint, segments: old.segments, version: old.version)
            encode(request, to: requestURL)
        }
        write(Data([1]), to: file("manual", suffix))
    }

    func requests() -> [TranslationRequest] {
        guard let files = try? fm.contentsOfDirectory(at: directory("requests"), includingPropertiesForKeys: nil) else { return [] }
        return files.compactMap { decode(TranslationRequest.self, from: $0) }.sorted { $0.created > $1.created }
    }

    func prune() {
        guard let files = try? fm.contentsOfDirectory(at: directory("messages"), includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let sorted = files.compactMap { url -> (String, Date)? in
            let key = url.deletingPathExtension().lastPathComponent
            guard Self.validKey(key), let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]), let date = values.contentModificationDate else { return nil }
            return (key, date)
        }.sorted { $0.1 > $1.1 }
        for (index, entry) in sorted.enumerated() where index >= Self.maximumMessages || Date().timeIntervalSince(entry.1) > Self.lifetime {
            remove(key: entry.0)
        }
    }

    private func remove(key: String) {
        guard Self.validKey(key) else { return }
        try? fm.removeItem(at: file("messages", key + ".eml"))
        for name in ["requests", "translated", "status", "views", "manual"] {
            guard let files = try? fm.contentsOfDirectory(at: directory(name), includingPropertiesForKeys: nil) else { continue }
            for url in files where url.lastPathComponent.hasPrefix(key + "-") { try? fm.removeItem(at: url) }
        }
        if last()?.key == key { try? fm.removeItem(at: root.appendingPathComponent("last.json")) }
    }

    func clear() {
        for name in ["messages", "requests", "translated", "status", "views", "manual"] { try? fm.removeItem(at: directory(name)) }
        try? fm.removeItem(at: root.appendingPathComponent("last.json"))
    }

    static func validKey(_ key: String) -> Bool { key.range(of: "\\A[0-9a-f]{64}\\z", options: .regularExpression) != nil }
    static func validVariant(_ variant: String) -> Bool { variant.range(of: "\\A[a-zA-Z0-9-]{1,40}\\z", options: .regularExpression) != nil }
}
