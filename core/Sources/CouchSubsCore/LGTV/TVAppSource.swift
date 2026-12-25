// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Android TV uygulamasının kaynağı ve güncelleme önerisi (#1809, CS-XDRMVH). TV'nin Play Store'undan kurulan kopyanın
/// güncellemesi yalnız mağazadan gelir, mağazadaki sürüm bu cihazdaki paketten haftalarca geride kalabilir: "güncelleyin"
/// denince TV'de yalnız "Aç" ve "Kaldır" çıkıyordu. Bu yüzden mağaza kopyası için öneri, kopya ancak `minPlayVersion`'dan
/// eskiyse çıkar.
///
/// TV 0.9.149'dan beri Play kopyası akışta `store=play` bildirir. Mağazaya ondan önce yalnız `unmarkedPlayVersions` çıktı; bu
/// iki sürümde kaynak, bu cihazın kaydından ya da TV'deki kopyanın imzasından anlaşılır, yoksa bilinmiyordur ve öneri çıkmaz.
/// Kaynağını bildirmeyen başka her sürüm telefondan ya da bilgisayardan hata ayıklamayla (ADB) kurulmuştur.
///
/// Windows ve Android `TvAppSource` ile aynı; ortak deneme dosyası tv-app-source.json.
public enum TVAppSource: String, Sendable, CaseIterable {
    case play
    case adb
    case unknown

    /// Bu cihazın TV kaydında kopya için bilinenler: Play kopyası mı (nil: bilinmiyor) ve son bilinen sürümü.
    public struct Known: Equatable, Sendable {
        public let fromPlay: Bool?
        public let version: String?
        public init(fromPlay: Bool?, version: String?) {
            self.fromPlay = fromPlay
            self.version = version
        }
    }

    /// Desteklenen en eski mağaza sürümü: bu sürümün kullandığı sunucu yolları ve olayları bugün de aynı (sonraki sürümler
    /// yalnız alan ekledi). TV ile bu cihaz arasındaki bir değişiklik eski TV uygulamasını bozarsa artırılır.
    public static let minPlayVersion = "0.9.140"

    /// Mağazaya gönderilmiş, kaynağını bildirmeyen sürümler.
    public static let unmarkedPlayVersions: Set<String> = ["0.9.140", "0.9.148"]

    /// `evidence`: TV'nin bildirdiği `store=play` ya da kopyanın okunan imzası (true: Play, false: bizim anahtarımız, nil: yok).
    public static func of(version: String, evidence: Bool?, known: Known? = nil) -> TVAppSource {
        if let evidence { return evidence ? .play : .adb }
        guard unmarkedPlayVersions.contains(version) else { return .adb }
        switch known?.fromPlay {
        case .some(true): return .play
        // Bu cihaz daha yeni bir sürüm kurmuştu; TV eskisini bildiriyorsa kopya kaldırılıp mağazadan kurulmuştur.
        case .some(false): return isNewer(known?.version ?? "", than: version) ? .play : .adb
        case .none: return .unknown
        }
    }

    /// Kayda yazılacak kaynak bilgisi: true Play, false ADB, nil bilinmiyor.
    public var fromPlay: Bool? {
        switch self {
        case .play: true
        case .adb: false
        case .unknown: nil
        }
    }

    /// Mağaza kopyası bu cihazla çalışmayacak kadar eski mi.
    public static func isPlayCopyTooOld(_ version: String) -> Bool { version.isEmpty || isNewer(minPlayVersion, than: version) }

    /// TV'deki sürüm için güncelleme önerilsin mi (`bundled`: bu cihazdaki paketin sürümü).
    public func suggestsUpdate(version: String, bundled: String) -> Bool {
        SubtitleServer.isTVAppOutdated(reported: version, bundled: bundled) && (self == .adb || Self.isPlayCopyTooOld(version))
    }

    /// TV'ye `link` olayıyla bildirilecek paket sürümü (boş: bildirilmez). TV uygulaması kendisinden yenisini görünce panelinde
    /// "TV uygulaması eski" yazıyor; öneri çıkmayacak Android TV kopyasına bildirilmez.
    public static func latest(for platform: TVAppPlatform?, version: String, reportsPlay: Bool, bundled: String, known: Known?) -> String {
        guard platform == .android, SubtitleServer.isTVAppOutdated(reported: version, bundled: bundled) else { return bundled }
        return of(version: version, evidence: reportsPlay ? true : nil, known: known).suggestsUpdate(version: version, bundled: bundled) ? bundled : ""
    }

    /// Günlük satırı: TV'de çalışan sürüm, kaynağı, bu cihazdaki paket ve önerinin neden çıktığı ya da çıkmadığı.
    public func logLine(version: String, bundled: String) -> String {
        let suggests = suggestsUpdate(version: version, bundled: bundled)
        let reason: String
        if bundled.isEmpty {
            reason = "paket sürümü bilinmiyor"
        } else if !SubtitleServer.isTVAppOutdated(reported: version, bundled: bundled) {
            reason = "güncel"
        } else if self == .adb {
            reason = "paket daha yeni"
        } else if suggests {
            reason = "mağaza kopyası desteklenen en eski sürümden, \(Self.minPlayVersion), eski"
        } else {
            reason = "mağaza kopyası desteklenen en eski sürümden, \(Self.minPlayVersion), eski değil; güncellemesi mağazadan kendiliğinden gelir"
        }
        return "TV uygulaması \(version.isEmpty ? SubtitleServer.unreportedTVAppVersion : version) (kaynak: \(label)), "
            + "paket \(bundled.isEmpty ? "?" : bundled): güncelleme \(suggests ? "önerildi" : "önerilmedi") (\(reason))"
    }

    private var label: String {
        switch self {
        case .play: "Google Play"
        case .adb: "hata ayıklama/ADB"
        case .unknown: "bilinmiyor, Google Play kopyası olabilir"
        }
    }

    private static func isNewer(_ version: String, than other: String) -> Bool {
        !version.isEmpty && SubtitleServer.isTVAppOutdated(reported: other, bundled: version)
    }
}

/// Android TV'de APK'nın kurulacağı profil. `pm install` seçeneksiz bütün profillere kurar (AOSP: USER_ALL): kullanıcı uygulamayı
/// TV'nin ayarlarından kaldırınca yalnız o profilden kalkıyor, kopya öbür profillerde kalıyor, Play Store da başka imzalı kopya
/// durduğu için kuramıyordu (#1809, CS-XDRMVH). Artık yalnız TV'de açık profile kurulur (Windows/Mac ve Android ile aynı).
public enum AndroidTVProfile {
    /// TV'nin ana profili (Android'de kullanıcı 0).
    public static let main = "0"

    /// TV'de şu an açık olan profilin numarası (Android 7+; daha eskisinde komut yok).
    public static let currentCommand = "shell:am get-current-user"

    /// `currentCommand` çıktısı yalnız bir sayıysa profil numarası, değilse nil.
    public static func number(from output: String) -> String? {
        let value = output.trimmingCharacters(in: .whitespacesAndNewlines)
        return (1...9).contains(value.count) && value.allSatisfy { ("0"..."9").contains($0) } ? value : nil
    }

    /// Kurulum komutunun profil seçeneği; profil bilinmiyorsa boş (bütün profiller).
    public static func option(_ user: String?) -> String { user.map { "--user \($0) " } ?? "" }

    /// Profil seçenekli kurulumu TV anlamadı (ne "Success" ne "Failure") ya da o profile izin vermedi: seçeneksiz denenir.
    public static func refused(_ output: String) -> Bool {
        (!output.contains("Success") && !output.contains("Failure")) || output.contains("INSTALL_FAILED_USER_RESTRICTED")
    }
}
