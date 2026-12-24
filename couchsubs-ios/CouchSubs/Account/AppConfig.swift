// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Gizli olmayan ama depoda durmayan ayarlar. Değerler `Config/Secrets.xcconfig`'ten (gitignore'da) Info.plist'e girer;
/// dosya yoksa boş kalır ve ilgili özellik kapanır (bkz. docs/ios-plan.md, "Sahibinin vermesi gerekenler").
enum AppConfig {
    private static func value(_ key: String) -> String? {
        guard let text = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty || trimmed.hasPrefix("$(") ? nil : trimmed
    }

    /// Firebase: GoogleService-Info.plist uygulamaya kopyalandıysa (derleme adımı, dosya varsa).
    static var hasFirebase: Bool { Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") != nil }

    static var facebookAppID: String? { value("FacebookAppID") }
    static var facebookClientToken: String? { value("FacebookClientToken") }

    /// Paket sunucusu (Cloudflare Worker, server/packs). Yoksa yalnız uygulamayla gelen paketler kullanılır.
    static var packsBaseURL: URL? { value("CSPacksBaseURL").flatMap(URL.init(string:)) }
    /// Yedek paket sunucusu adresi (workers.dev'e ulaşamayan ağlar için, #583); aynı Worker.
    static var packsFallbackURL: URL? { value("CSPacksFallbackURL").flatMap(URL.init(string:)) }
    /// Paket isteklerinin imzası (`PackSigning`); yoksa paket indirme kapalı (sunucu imzasız isteği reddeder).
    static var packsSecret: String? { value("CSPacksAppSecret") }

    /// Sitedeki gizlilik ve sık sorulan sorular sayfaları (Mac ve Windows ile aynı adresler).
    static let privacyURL = URL(string: "https://couchsubs.enmeraapps.com/gizlilik.html")!
    static let helpURL = URL(string: "https://couchsubs.enmeraapps.com/sss.html")!
}
