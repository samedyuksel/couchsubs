// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Ayarlar'daki "Uygulama Sürümü" satırı (iPhone): App Store'daki sürüm iTunes arama hizmetinden okunur, yüklü sürümle
/// sayısal karşılaştırılır. Ağ isteği uygulamadadır; burası yalnız adres, yanıtın okunması ve karar.
public enum StoreVersion {
    /// Durum yalnız gerçek bir denetimden sonra yazılır; denetim yoksa nil.
    public enum Status: Equatable, Sendable { case upToDate, updateAvailable }

    /// Mağazadaki sürüm ve App Store sayfası.
    public struct Listing: Equatable, Sendable {
        public let version: String
        public let page: URL?

        public init(version: String, page: URL?) {
            self.version = version
            self.page = page
        }
    }

    /// En çok günde bir sorulur.
    public static let interval: TimeInterval = 24 * 60 * 60
    /// Yanıt alınamazsa bu kadar sonra yeniden denenir (ekran her açılışta art arda sormasın).
    public static let retryInterval: TimeInterval = 10 * 60

    /// Yalnız paket kimliği ve ülke gider.
    public static func lookupURL(bundleId: String, country: String = "tr") -> URL? {
        guard !bundleId.isEmpty, var parts = URLComponents(string: "https://itunes.apple.com/lookup") else { return nil }
        parts.queryItems = [URLQueryItem(name: "bundleId", value: bundleId), URLQueryItem(name: "country", value: country)]
        return parts.url
    }

    /// Arama yanıtındaki sürüm; kayıt yoksa, başka uygulamaya aitse ya da sürüm okunamıyorsa nil.
    public static func listing(from data: Data, bundleId: String) -> Listing? {
        struct Response: Decodable {
            struct Entry: Decodable {
                let bundleId: String?
                let version: String?
                let trackViewUrl: String?
            }
            let results: [Entry]
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              let entry = response.results.first(where: { $0.bundleId == bundleId }),
              let version = entry.version, components(version) != nil else { return nil }
        // Yalnız App Store adresi açılır.
        let page = entry.trackViewUrl.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" && $0.host == "apps.apple.com" ? $0 : nil }
        return Listing(version: version, page: page)
    }

    /// Mağazadaki sürüm daha yeniyse güncelleme var; aynı ya da eskiyse (inceleme sonrası yayın gecikmesi) güncel. Sürümlerden
    /// biri okunamıyorsa nil.
    public static func status(installed: String, latest: String) -> Status? {
        guard let mine = components(installed), let store = components(latest) else { return nil }
        for index in 0..<max(mine.count, store.count) {
            let left = index < mine.count ? mine[index] : 0, right = index < store.count ? store[index] : 0
            if left != right { return right > left ? .updateAvailable : .upToDate }
        }
        return .upToDate
    }

    /// Son denetim hâlâ geçerli mi (bir günden yeni; saat geri alındıysa geçersiz).
    public static func isFresh(checkedAt: Date?, now: Date) -> Bool {
        guard let checkedAt else { return false }
        let age = now.timeIntervalSince(checkedAt)
        return age >= 0 && age < interval
    }

    /// "1.0.33" → [1, 0, 33]; sayı olmayan bölüm varsa nil.
    static func components(_ version: String) -> [Int]? {
        let parts = version.trimmingCharacters(in: .whitespaces).split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part in part.allSatisfy(\.isASCII) && part.allSatisfy(\.isNumber) ? Int(part) : nil }
        return !numbers.isEmpty && numbers.count == parts.count ? numbers : nil
    }
}

/// Cihazlar › TV kartındaki "TV Uygulaması" satırının durumu ve düğmesi.
public enum TVAppRowState: Equatable, Sendable {
    /// Bu cihazdaki paketle aynı ya da daha yeni.
    case upToDate
    case updateAvailable
    case notInstalled
    /// Kurulu olup olmadığı ya da sürümü denetlenemedi: yalnız biliniyorsa sürüm yazılır.
    case unknown

    /// `missing`: TV'de uygulama yok (denetim sonucu); `updateFound`: denetim daha yeni sürüm buldu; `installed`: TV'nin bilinen
    /// sürümü; `bundled`: bu cihazın kurabildiği sürüm.
    public static func of(missing: Bool, updateFound: Bool, installed: String?, bundled: String?) -> TVAppRowState {
        if updateFound { return .updateAvailable }
        if missing { return .notInstalled }
        guard let installed, let bundled, let status = StoreVersion.status(installed: installed, latest: bundled) else { return .unknown }
        return status == .updateAvailable ? .updateAvailable : .upToDate
    }
}
