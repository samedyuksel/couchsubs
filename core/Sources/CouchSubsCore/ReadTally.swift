// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Otomatik ekran yazısı alanında okunan satırların hangi süzgeçte atıldığı (#1774 tanısı, davranışı değiştirmez).
/// Okuma boş olmadığı hâlde bütün satırlar süzgeçlerde elenince alan "yazı okunmadı" diye reddediliyordu; hangi süzgecin
/// attığı günlükte görünmüyordu. Ret satırına `summary` eklenir: "okunan 7: sözcük değil 3, düşük güven 2; atılan:
/// «…», «…»". Süzgeç adları sabit sırada (`order`), sıfır olanlar yazılmaz; ilk iki atılan satırın ilk 30 karakteri (sondaki boşluk kırpılır).
/// Windows ReadTally.cs ve Android ReadTally.kt aynı; ortak deneme dosyası Fixtures/read-tally.json.
public final class ReadTally {
    /// Süzgeçlerin günlükteki sırası (okuma hattındaki sırayla); bilinmeyen ad sona, eklendiği sırayla.
    public static let order = ["telefon", "altyazı", "harita tuş çubuğu", "tuş çubuğu", "çöp", "paket etiketi", "eğik",
                               "tuhaf harf", "logo", "sözcük değil", "saat", "kenar", "düşük güven", "emin değil"]
    static let excerptLength = 30

    /// Süzgeçlerden önce okunan satır sayısı.
    public var read = 0
    private var counts: [String: Int] = [:]
    private var extra: [String] = []
    private var samples: [String] = []

    public init(read: Int = 0) { self.read = read }

    /// `text` satırı `filter` süzgecinde atıldı.
    public func drop(_ filter: String, _ text: String) {
        if counts[filter] == nil, !Self.order.contains(filter) { extra.append(filter) }
        counts[filter, default: 0] += 1
        guard samples.count < 2 else { return }
        let plain = IconText.plain(text)
        guard !plain.isEmpty else { return }
        samples.append(plain.count > Self.excerptLength
                       ? String(plain.prefix(Self.excerptLength)).trimmingCharacters(in: .whitespaces) + "…" : plain)
    }

    /// Süzgeçten geçerse true; geçmezse atılan satırı sayar (`filter`'a yazılır).
    @discardableResult
    func keep(_ filter: String, _ text: String, _ kept: Bool) -> Bool {
        if !kept { drop(filter, text) }
        return kept
    }

    /// `before`'da olup `after`'da kalmayan satırlar (metne göre) `filter`'da atıldı.
    func dropped(_ filter: String, before: [TextLine], after: [TextLine]) {
        guard before.count > after.count else { return }
        var left = after.map(\.text)
        var gone: [String] = []
        for line in before {
            if let at = left.firstIndex(of: line.text) { left.remove(at: at) } else { gone.append(line.text) }
        }
        for i in 0..<(before.count - after.count) { drop(filter, i < gone.count ? gone[i] : "") }
    }

    /// Okunan satır ve süzgeç sayıları: "okunan 7: sözcük değil 3, düşük güven 2" (seyreltme anahtarı).
    public var countsText: String {
        let parts = (Self.order + extra).compactMap { name in counts[name].map { "\(name) \($0)" } }
        return "okunan \(read)" + (parts.isEmpty ? "" : ": " + parts.joined(separator: ", "))
    }

    /// Günlük satırı: sayılar ve ilk iki atılan satır.
    public var summary: String {
        countsText + (samples.isEmpty ? "" : "; atılan: " + samples.map { "«\($0)»" }.joined(separator: ", "))
    }

    /// Ret satırının kendi seyreltmesi: aynı alan + aynı sayılar `repeatMs`'de bir (DropLog'un dakika ve tekrar sınırına
    /// takılmaz).
    public final class Log {
        public static let repeatMs = 15_000
        private var seen: [String: Int] = [:]
        private let lock = NSLock()

        public init() {}

        public func due(area: String, counts: String, now: Int) -> Bool {
            let key = area + "|" + counts
            lock.lock()
            defer { lock.unlock() }
            if let last = seen[key], now >= last, now - last < Self.repeatMs { return false }
            if seen.count > 128 { seen.removeAll() }
            seen[key] = now
            return true
        }
    }
}
