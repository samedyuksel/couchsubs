// SPDX-License-Identifier: AGPL-3.0-only

import CouchSubsCore
import Foundation

/// Ayarlar › "Uygulama Sürümü" satırının durumu: App Store'daki sürüm en çok günde bir, Ayarlar açılınca sorulur; yalnız paket
/// kimliği gider. Durum gerçek bir denetimden gelir: yanıt yoksa, TestFlight'ta ve geliştirici derlemesinde nil.
@MainActor
final class AppVersionCheck: ObservableObject {
    static let shared = AppVersionCheck()

    @Published private(set) var status: StoreVersion.Status?
    /// "Güncelle" düğmesinin açtığı App Store sayfası.
    private(set) var page = AppVersionCheck.storePage

    static let storePage = URL(string: "https://apps.apple.com/app/id6833558947")!
    private static let latestKey = "storeVersion.latest"
    private static let checkedKey = "storeVersion.checkedAt"

    private let defaults: UserDefaults
    private let installed: String
    private let bundleId: String
    private let enabled: Bool
    private let fetch: @Sendable (URL) async throws -> Data
    private var failedAt: Date?
    private var checking = false

    init(defaults: UserDefaults = .standard, installed: String = AppIdentity.version, bundleId: String = Bundle.main.bundleIdentifier ?? "",
         enabled: Bool = AppVersionCheck.fromAppStore, fetch: @escaping @Sendable (URL) async throws -> Data = AppVersionCheck.download) {
        self.defaults = defaults
        self.installed = installed
        self.bundleId = bundleId
        self.enabled = enabled
        self.fetch = fetch
    }

    func checkIfNeeded(now: Date = Date()) async {
        guard enabled, !checking else { return }
        if StoreVersion.isFresh(checkedAt: defaults.object(forKey: Self.checkedKey) as? Date, now: now),
           let latest = defaults.string(forKey: Self.latestKey) {
            status = StoreVersion.status(installed: installed, latest: latest)
            return
        }
        status = nil
        if let failedAt, now.timeIntervalSince(failedAt) < StoreVersion.retryInterval { return }
        guard let url = StoreVersion.lookupURL(bundleId: bundleId) else { return }
        checking = true
        defer { checking = false }
        guard let data = try? await fetch(url), let listing = StoreVersion.listing(from: data, bundleId: bundleId) else {
            failedAt = now
            return
        }
        failedAt = nil
        defaults.set(listing.version, forKey: Self.latestKey)
        defaults.set(now, forKey: Self.checkedKey)
        if let page = listing.page { self.page = page }
        status = StoreVersion.status(installed: installed, latest: listing.version)
    }

    #if DEBUG
    /// Vitrin kipi (ekran görüntüleri).
    func showcase() { status = .upToDate }
    #endif

    /// App Store'dan kurulmuş kopya mı: TestFlight'ın makbuzu "sandboxReceipt" adını taşır, geliştirici derlemesinde makbuz yok.
    nonisolated static var fromAppStore: Bool {
        #if DEBUG
        return false
        #else
        guard let receipt = Bundle.main.appStoreReceiptURL else { return false }
        return receipt.lastPathComponent != "sandboxReceipt"
        #endif
    }

    @Sendable nonisolated static func download(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpShouldHandleCookies = false
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
