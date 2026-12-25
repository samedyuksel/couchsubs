// SPDX-License-Identifier: AGPL-3.0-only

import CouchSubsCore

/// Ayarlar › Cihazlar › TV kartındaki "TV Uygulaması" satırı: sürüm, durum ve duruma göre tek eylem. Yalnız bilinen
/// gösterilir; durum bilinmiyorsa sürüm (o da yoksa "Bilinmiyor") yazılır. Kurulum mantığı değişmez, yalnız özetlenir
/// (Windows, iPhone ve Android ile aynı satır).
struct TVAppRow: Equatable {
    enum Status { case upToDate, updateAvailable, notInstalled }
    enum Action { case install, update, reinstall }

    var version: String?
    var status: Status?
    var action: Action?
    /// Google Play'den kurulmuş eski kopya: güncellemesi TV'deki Play Store'dan, Mac kurmayı önermez.
    var fromPlay = false

    /// `missing`: TV, uygulamanın kurulu olmadığını söyledi. `running`: bağlı TV uygulamasının bildirdiği sürüm (boş:
    /// sürüm bildirmeyen çok eski uygulama). `installed`: bu Mac'in kurduğu son sürüm. `canInstall`: TV'nin paketi bu
    /// Mac'te var.
    static func make(state: TVAppState, outdated: TVAppOutdated?, stale: Bool, missing: Bool, running: String?,
                     installed: @autoclosure () -> String?, canInstall: Bool, connected: Bool) -> TVAppRow {
        if let outdated {
            let play = outdated.fromPlay && !stale
            return TVAppRow(version: outdated.installed, status: .updateAvailable, action: canInstall && !play ? .update : nil,
                            fromPlay: play)
        }
        // TV uygulaması bağlı değilken yeniden kurulabilir (#352, #389); bağlıyken gerek yok.
        let reinstall: Action? = canInstall && !connected ? .reinstall : nil
        if case .upToDate(let version) = state { return TVAppRow(version: version, status: .upToDate, action: reinstall) }
        if connected, let running, !running.isEmpty {
            // Bağlı uygulama eskiyse `outdated` dolu olurdu; paket yoksa karşılaştırılamaz, yalnız sürüm yazılır.
            return TVAppRow(version: running, status: canInstall ? .upToDate : nil, action: nil)
        }
        // Kayıt Anahtarlık'tan okunur; yalnız durum başka yerden bilinmiyorken bakılır.
        let remembered = installed()
        if missing, !connected, remembered == nil {
            return TVAppRow(version: nil, status: .notInstalled, action: canInstall ? .install : nil)
        }
        return TVAppRow(version: remembered, status: nil, action: reinstall)
    }
}

extension TVAppState {
    /// TV uygulaması kartında yapılacak ya da izlenecek bir şey var (adım, soru, hata, süren kurulum).
    var showsSteps: Bool {
        switch self {
        case .unknown, .upToDate: false
        default: true
        }
    }
}
