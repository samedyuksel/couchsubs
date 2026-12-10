// SPDX-License-Identifier: AGPL-3.0-only

import CoreGraphics
import Foundation

/// Ekran yazısı çevirisinin takibi: özgün yazı ekrandan kalkınca çevirisi de aynı anda kalkar, menü değişince eski çeviri
/// kalmaz. Çeviri yazı tanımanın sonraki turunu (yarım saniye ile birkaç saniye) bekliyordu; menüden çıkınca eski menünün
/// Türkçesi oyunun üstünde asılı kalıyordu. Her karede, çevirisi gösterilen her öğenin kutusunun küçük gri izi (`cols` x
/// `rows`) ilk görüldüğü izle karşılaştırılır (Pearson ilintisinin büyüklüğü; seçim gezince ters dönen renk aynı yazıdır):
/// - İz düzleşti ya da ilinti `instantCorrelation`'ın altında (yerinde başka yazı): çeviri aynı karede kalkar.
/// - İlinti `goneCorrelation`'ın altına düşüp `settleFrames` kare öyle kalırsa (belirsiz sapma) yazı yok sayılır.
/// - Kalkan yazının izi yeniden `backCorrelation`'a çıkıp `settleFrames` kare öyle kalırsa (geçiş efekti bitti) geri gelir.
///   İki eşik arası değişmez: titreme olmaz.
/// - İlk izi düz (yazısız) olan öğe hemen yok sayılır: yazı okunduğu karede vardı, bu karede yok.
/// "Ekranı çevir" (tek seferlik) öğeleri (`visible(_:oneShot:patch:)`'in ilk `oneShot` öğesi) bunlardan ayrıdır, anında
/// kalkmaz. Karanlık sahnede soluk yazının izi ara ara düzleşiyor, geçiş efekti bir iki kare başka yazı gösteriyordu: görev
/// brifinginde sekmeler kalkıp geri gelmiyor, haritada öğeler titriyordu (CS-K8SY6V). Bu öğeler yalnız sayfa değişince
/// kalkar: başvuru izi yazılı görünür öğelerin çoğunluğu en az `oneShotSettleFrames` kare (~1 sn) üst üste bozuk kaldıysa,
/// o karede izi bozuk olan bütün "Ekranı çevir" öğeleri birlikte kalkar. Çoğu yerindeyken tek öğe kalkmaz; ilk izi düz
/// öğe hemen yok sayılmaz, yalnız bu çoğunlukla kalkar. Geri gelme otomatik alanlarla aynı.
/// Telefon kartı, balonlar, sohbet paneli ve özgün stili olmayan öğe izlenmez (yerleri özgün yazının yeri değil).
/// Windows (ScreenPresence.cs) ve Android (ScreenPresence.kt) aynı kuralı, aynı eşikleri kullanır; ortak deneme dosyası
/// Fixtures/screen-presence.json.
public struct ScreenPresence: Sendable {
    public static let cols = 24
    public static let rows = 6
    public static let goneCorrelation = 0.5
    /// İlinti bundan da düşükse (iz düz ya da yerinde başka yazı) çeviri beklemeden, aynı karede kalkar.
    public static let instantCorrelation = 0.3
    public static let backCorrelation = 0.8
    public static let settleFrames = 2
    /// "Ekranı çevir" öğelerinin çoğunluğu bu kadar kare (~1 sn) üst üste bozuk kalmadan hiçbiri kalkmaz.
    public static let oneShotSettleFrames = 5
    /// İzin parlaklık sapması bundan küçükse düzdür (yazı yok).
    public static let flatDeviation = 6.0

    struct Entry: Sendable {
        var reference: [Int]
        var visible: Bool
        var streak = 0
        /// "Ekranı çevir" öğesinin ilk izi düz (karanlıkta soluk yazı): ilintisi ölçülemez, çoğunlukta sayılmaz.
        var flatReference = false
    }

    private var entries: [String: Entry] = [:]
    /// Son `visible` çağrısında görünürlüğü değişen öğelerin (sırasıyla) nedeni: kaldırma türü (anlık, yerleşik, çoğunluk),
    /// ilinti ve iz sapması (günlük için; `note`).
    public private(set) var reasons: [Int: String] = [:]

    public init() {}

    /// İzlenen öğe mi.
    public static func tracks(_ item: ScreenTranslation.Item) -> Bool {
        item.look != nil && ScreenFit.takesPart(item) && item.panel == nil
    }

    static func key(_ item: ScreenTranslation.Item) -> String {
        func r(_ v: Double) -> Int { Int((v * 1000).rounded()) }
        return "\(item.source)|\(r(item.box.left)),\(r(item.box.top)),\(r(item.box.right)),\(r(item.box.bottom))"
    }

    /// İki izin ilintisinin büyüklüğü (0…1); biri düzse nil.
    static func correlation(_ a: [Int], _ b: [Int]) -> Double? {
        guard a.count == b.count, !a.isEmpty else { return nil }
        let n = Double(a.count)
        let ma = Double(a.reduce(0, +)) / n, mb = Double(b.reduce(0, +)) / n
        var sab = 0.0, saa = 0.0, sbb = 0.0
        for i in a.indices {
            let x = Double(a[i]) - ma, y = Double(b[i]) - mb
            sab += x * y
            saa += x * x
            sbb += y * y
        }
        guard (saa / n).squareRoot() >= flatDeviation, (sbb / n).squareRoot() >= flatDeviation else { return nil }
        return abs(sab / (saa * sbb).squareRoot())
    }

    /// İzin parlaklık sapması (standart sapma).
    static func deviation(_ a: [Int]) -> Double {
        guard !a.isEmpty else { return 0 }
        let n = Double(a.count), m = Double(a.reduce(0, +)) / n
        return (a.reduce(0.0) { $0 + (Double($1) - m) * (Double($1) - m) } / n).squareRoot()
    }

    static func flat(_ a: [Int]) -> Bool {
        a.isEmpty || deviation(a) < flatDeviation
    }

    /// Günlük notu: "çoğunluk 3/3, 5 kare; ilinti 0,12, iz sapması 3,4" (Windows ve Android aynı biçim).
    public static func note(kind: String?, score: Double?, deviation: Double) -> String {
        func number(_ v: Double, _ format: String) -> String {
            String(format: format, v).replacingOccurrences(of: ".", with: ",")
        }
        let measured = "ilinti \(score.map { number($0, "%.2f") } ?? "yok"), iz sapması \(number(deviation, "%.1f"))"
        return kind.map { "\($0); \(measured)" } ?? measured
    }

    /// Bu karede görünür olan öğeler. `patch`: öğenin kutusunun bu karedeki izi (`cols` x `rows` parlaklık, satır satır);
    /// kutu karenin dışındaysa nil (öğe görünür kalır). Önceki karelerde izlenip artık listede olmayan öğeler unutulur.
    /// `oneShot`: listenin başındaki bu kadar öğe "Ekranı çevir" sonucudur (anında kalkmaz, çoğunlukla kalkar).
    public mutating func visible(_ items: [ScreenTranslation.Item], oneShot: Int = 0, patch: (TextBox) -> [Int]?) -> [Bool] {
        struct Look {
            var key: String
            var entry: Entry
            var score: Double?
            var deviation: Double
            var bad: Bool
        }
        var kept: [String: Entry] = [:]
        var looks: [Look?] = []
        var result: [Bool] = []
        reasons = [:]
        // 1. Her öğenin izi ölçülür, bozuk (ya da geri gelen) kare sayısı güncellenir.
        for (index, item) in items.enumerated() {
            guard Self.tracks(item) else {
                looks.append(nil)
                result.append(true)
                continue
            }
            let key = Self.key(item)
            guard let now = patch(item.box) else {
                if let entry = entries[key] { kept[key] = entry }
                looks.append(nil)
                result.append(entries[key]?.visible ?? true)
                continue
            }
            guard var entry = kept[key] ?? entries[key] else {
                let flat = Self.flat(now)
                let entry = Entry(reference: now, visible: index < oneShot || !flat, flatReference: index < oneShot && flat)
                kept[key] = entry
                looks.append(nil)
                result.append(entry.visible)
                continue
            }
            let measured = Self.correlation(entry.reference, now)
            let score = measured ?? 0
            let flips = entry.visible ? score < Self.goneCorrelation : score >= Self.backCorrelation
            entry.streak = flips ? entry.streak + 1 : 0
            kept[key] = entry
            looks.append(Look(key: key, entry: entry, score: measured, deviation: Self.deviation(now),
                              bad: entry.visible && score < Self.goneCorrelation))
            result.append(entry.visible)
        }
        // 2. "Ekranı çevir": başvuru izi yazılı görünür öğelerin çoğunluğu ~1 sn bozuk kaldıysa sayfa değişti.
        var voters = 0, settled = 0
        for index in 0..<min(oneShot, looks.count) {
            guard let look = looks[index], look.entry.visible, !look.entry.flatReference else { continue }
            voters += 1
            if look.bad && look.entry.streak >= Self.oneShotSettleFrames { settled += 1 }
        }
        let pageGone = voters > 0 && settled * 2 > voters
        // 3. Kararlar.
        for index in looks.indices {
            guard var look = looks[index] else { continue }
            var kind: String?
            if look.entry.visible {
                if index < oneShot {
                    guard pageGone, look.bad else { continue }
                    kind = "çoğunluk \(settled)/\(voters), \(look.entry.streak) kare"
                } else if (look.score ?? 0) < Self.instantCorrelation {
                    // Yazı silindi (iz düz) ya da yerinde bambaşka yazı var: beklemeden, bu karede kalkar.
                    kind = "anlık"
                } else if look.entry.streak >= Self.settleFrames {
                    kind = "yerleşik, \(look.entry.streak) kare"
                } else {
                    continue
                }
            } else if look.entry.streak < Self.settleFrames {
                continue
            }
            look.entry.visible.toggle()
            look.entry.streak = 0
            kept[look.key] = look.entry
            result[index] = look.entry.visible
            reasons[index] = Self.note(kind: kind, score: look.score, deviation: look.deviation)
        }
        entries = kept
        return result
    }

    /// Kutunun izi: kutu `cols` x `rows` ızgaraya küçültülür, her hücrenin parlaklığı (0-255).
    public static func patch(_ frame: CGImage, box: TextBox) -> [Int]? {
        let w = Double(frame.width), h = Double(frame.height)
        let rect = CGRect(x: box.left * w, y: box.top * h, width: (box.right - box.left) * w, height: (box.bottom - box.top) * h)
        guard rect.width >= 2, rect.height >= 2, let pixels = GamePhonePixels(frame, in: rect, width: cols, height: rows) else { return nil }
        return (0..<(cols * rows)).map { i in
            let p = i * 4
            return (Int(pixels.bytes[p]) * 299 + Int(pixels.bytes[p + 1]) * 587 + Int(pixels.bytes[p + 2]) * 114) / 1000
        }
    }

    /// Öğenin özgün yazısı kalktı mı (son karede yok sayıldı).
    public func hidden(_ item: ScreenTranslation.Item) -> Bool {
        Self.tracks(item) && entries[Self.key(item)]?.visible == false
    }

    public mutating func reset() {
        entries = [:]
        reasons = [:]
    }
}
