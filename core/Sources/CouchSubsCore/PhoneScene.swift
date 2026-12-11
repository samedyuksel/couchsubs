// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Açık telefonun yerindeki sahnenin kaba görünüşü: telefonun gövdesini kaplayan 8×3 bloğun ortalama tonları. El titreyen
/// telefonda (#1385 CS-3XU7G3, CS-J2BUG2; Android beta.126) sıkı arama 30 sn'de 88 aramanın yalnız 13–37'sinde buluyor
/// ("kasa kenarı düz değil", "hoparlör yarığı yok"), iz benzerliği %0–55, telefon 1,0–1,1 sn'de kapanıp 0,7–8 sn'de yeniden
/// açılıyordu; her kapanışta TV'deki telefon kutusu siliniyordu. Kaba bloklar birkaç piksellik kaymadan etkilenmez: sahne
/// aynı kaldıkça telefon `GamePhoneTracker.steadyGraceMs`'e dek tutulur. Telefon indirilince yerinde oyunun sahnesi kalır,
/// blokların parlaklığı ya da deseni değişir (`same` tutmaz), telefon her zamanki sürede kapanır ve TV kutusu
/// beklemeden kalkar. Windows (PhoneScene.cs) ve Android (PhoneScene.kt) aynı örnekler ve eşikler.
enum PhoneScene {
    /// Blokların telefonun ekseni boyunca (0: hoparlör yarığı, 1: alt çentik) sınırları.
    static let along: [Double] = [0.0, 0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875, 1.0]
    /// Blokların eksene dik (boyun oranı) sınırları: telefonun gövdesi.
    static let across: [Double] = [-0.24, -0.08, 0.08, 0.24]
    /// Her bloğun içinde bir yönde örnek sayısı (3×3).
    static let steps = 3
    /// Ortalama ton (0–255) en çok bu kadar değişebilir.
    static let maxToneShift = 28.0
    /// Blok desenlerinin ilintisi (-1…1) en az bu olmalı (iki desenin de sapması `flatSpread`'den büyükse).
    static let minCorrelation = 0.45
    /// Blokların sapması (ton) bundan azsa desen düz sayılır: yalnız ortalamaya bakılır.
    static let flatSpread = 6.0
    /// İki desenin sapması en çok bu oranda farklı olabilir (düz telefon ekranının yerinde kalabalık sahne).
    static let maxSpreadRatio = 2.0

    /// `pose`'taki (görüntüye göre 0..1) telefonun blok ortalamaları (0–255); `raw` 400×225 ızgaranın ham tonu (dört noktanın
    /// tonu × 256).
    static func measure(_ pose: GamePhoneGeometry.Pose, raw: (Int, Int) -> Int) -> [Double]? {
        let topX = pose.topX * 400, topY = pose.topY * 225
        let axisX = (pose.bottomX - pose.topX) * 400, h = (pose.bottomY - pose.topY) * 225
        guard topX.isFinite, topY.isFinite, axisX.isFinite, h.isFinite, h > 20 else { return nil }
        var out: [Double] = []
        out.reserveCapacity((along.count - 1) * (across.count - 1))
        for i in 0..<(along.count - 1) {
            for j in 0..<(across.count - 1) {
                var sum = 0
                for a in 0..<steps {
                    let t = along[i] + (Double(a) + 0.5) / Double(steps) * (along[i + 1] - along[i])
                    for b in 0..<steps {
                        let r = across[j] + (Double(b) + 0.5) / Double(steps) * (across[j + 1] - across[j])
                        let x = Int((topX + t * axisX + r * h).rounded(.toNearestOrEven))
                        let y = Int((topY + t * h - r * axisX).rounded(.toNearestOrEven))
                        sum += raw(min(399, max(0, x)), min(224, max(0, y)))
                    }
                }
                out.append(Double(sum) / Double(steps * steps) / 1024)
            }
        }
        return out
    }

    /// Son gerçek gözlemdeki sahne (`recorded`) son yerde hâlâ aynı mı: ortalama ton `maxToneShift`'ten az değişmiş ve
    /// desen (iki taraf da düz değilse) en az `minCorrelation` ilintili.
    static func same(_ recorded: [Double], _ current: [Double]) -> Bool {
        guard recorded.count == current.count, !recorded.isEmpty else { return false }
        let n = Double(recorded.count)
        let ma = recorded.reduce(0, +) / n, mb = current.reduce(0, +) / n
        guard abs(ma - mb) <= maxToneShift else { return false }
        var sab = 0.0, saa = 0.0, sbb = 0.0
        for (a, b) in zip(recorded, current) {
            sab += (a - ma) * (b - mb)
            saa += (a - ma) * (a - ma)
            sbb += (b - mb) * (b - mb)
        }
        let sa = (saa / n).squareRoot(), sb = (sbb / n).squareRoot()
        if sa < flatSpread, sb < flatSpread { return true }
        guard sa >= flatSpread, sb >= flatSpread, max(sa, sb) <= maxSpreadRatio * min(sa, sb) else { return false }
        return sab / (saa * sbb).squareRoot() >= minCorrelation
    }
}
