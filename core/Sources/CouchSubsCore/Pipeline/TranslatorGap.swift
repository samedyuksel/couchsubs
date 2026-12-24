// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Ana ekranın "çeviri yok" uyarısı ne zaman gösterilir. Ücretsiz motor bu Mac'te yokken (`unsupported`; macOS 26 öncesi)
/// satırlar oyun paketinden geliyorsa uyarı yanlıştır: paketle oynayan kullanıcı onu sürekli görüyordu. Uyarı ancak art arda
/// `limit` satır çevrilemeyince çıkar, çevrilen ilk satırda kalkar. İndirilmemiş dil paketi (`needsDownload`) tek adımla
/// düzeldiği için hemen söylenir.
public struct TranslatorGap: Equatable, Sendable {
    public static let limit = 3
    /// Çevrilen son satırdan beri motorun çeviremediği satırlar.
    public private(set) var missed = 0

    public init() {}

    /// Yeni oturum ya da çevrilen satır (paketten ya da motordan).
    public mutating func reset() { missed = 0 }

    /// Motor satırı çeviremedi.
    public mutating func lineFailed() { missed += 1 }

    /// `packOnly`: "Yalnızca Oyun Paketi" etkili, motora hiç gidilmez. `usesPacks`: satırlar oyun paketlerinde aranıyor.
    public func needsWarning(_ status: TranslatorStatus, packOnly: Bool, usesPacks: Bool) -> Bool {
        switch status {
        case .ready: return false
        case .needsDownload: return !packOnly
        case .unsupported: return !packOnly && (!usesPacks || missed >= Self.limit)
        }
    }
}
