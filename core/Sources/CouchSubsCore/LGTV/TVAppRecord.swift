// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Android TV uygulamasının Mac'teki kaydı: son bilinen sürümü ve kaynağı (TV'nin Play Store'u mu, bu Mac'in kurduğu APK mı).
/// Mağaza kopyası için "güncelleyin" denmez (#1809; kural `TVAppSource`). Kaynak kaydı yoksa sürümü bu Mac kurmuştur (kaynak
/// yazılmadan önceki sürümler yalnız kendi kurduğunu yazıyordu). Windows `TvAppRecord` ile aynı; iPhone'da kayıt `InstalledTVApp`.
public final class TVAppRecord {
    private let store: AppStore
    private var lastLine: String?

    public init(store: AppStore) { self.store = store }

    /// Kayıt; TV uygulaması hiç kurulmadıysa/bildirilmediyse nil.
    public var known: TVAppSource.Known? {
        guard let version = store.load(String.self, for: StoreKey.tvAppVersion), !version.isEmpty else { return nil }
        return TVAppSource.Known(fromPlay: store.load(Bool.self, for: StoreKey.tvAppFromPlay) ?? false, version: version)
    }

    private func save(_ version: String, fromPlay: Bool) {
        store.save(version, for: StoreKey.tvAppVersion)
        store.save(fromPlay, for: StoreKey.tvAppFromPlay)
    }

    /// Kurulum ya da denetim bitti. Kurucu, paketten eski bir sürümü yalnız dokunmadığı mağaza kopyasında döndürür.
    public func saveInstalled(_ version: String, bundled: String) {
        save(version, fromPlay: SubtitleServer.isTVAppOutdated(reported: version, bundled: bundled))
    }

    /// Kayıttaki kopya bu paketle kurulmalı/güncellenmeli mi.
    public func needsInstall(_ bundled: String) -> Bool {
        guard let known else { return true }
        return (known.fromPlay == true ? TVAppSource.play : .adb).suggestsUpdate(version: known.version ?? "", bundled: bundled)
    }

    /// TV uygulaması bağlanıp sürümünü bildirdi: kaynağı bulunur, kayıt düzeltilir, karar günlüğe bir kez yazılır.
    public func report(_ version: String, fromPlay: Bool, bundled: String) -> TVAppSource {
        let known = known
        let source = TVAppSource.of(version: version, evidence: fromPlay ? true : nil, known: known)
        if source == .play, !version.isEmpty, known?.fromPlay != true || known?.version != version { save(version, fromPlay: true) }
        // Mağaza kopyasının yerine telefondan ya da bilgisayardan kurulan kopya geçmiş.
        if source == .adb, known?.fromPlay == true {
            if version.isEmpty { store.remove(StoreKey.tvAppVersion) } else { save(version, fromPlay: false) }
        }
        let line = source.logLine(version: version, bundled: bundled)
        if line != lastLine { SubtitleLog.write(line) }
        lastLine = line
        return source
    }
}
