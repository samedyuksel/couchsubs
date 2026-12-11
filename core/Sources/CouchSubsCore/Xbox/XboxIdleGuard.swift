// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Xbox'ın boşta atmasına karşı kumandadan küçük dokunuşların zamanı (#1599, #1826). Oyuncu Xbox'a bağlı kendi kumandasıyla
/// oynar, yayına girdi gitmez; Xbox `WarningForBeingIdle` gönderip `secondsUntilKick` sn sonra `KickForBeingIdle` ile kapatır.
///
/// #1599 uyarıda tek dokunuş gönderiyordu. Günlüklerde (#1826, #1717, CS-T5EBG4, CS-MHR3KN, CS-6KD36K) bu tek dokunuş
/// yalnız uyarının ardından oyun odağını kaybetmediğinde işe yaradı (Xbox 10 dk sonra yeni uyarı gönderdi); uyarıdan
/// 0,1-0,3 sn sonra titleinfo `focused:false` geldiğinde her seferinde 120 sn sonra atıldı ve atmadan sonra yeni oturumlarda
/// görüntü 0 bayt kalabildi. Şimdi: yayın sürerken 4 dk'da bir önleyici dokunuş (uyarı hiç gelmesin), uyarıda hemen, oyun
/// odağı gidince yine ve geri sayım boyunca 5/15/30/60/90. sn'de. Ortak deneme dosyası Fixtures/xbox-idle-guard.json.
public struct XboxIdleGuard: Equatable {
    /// Önleyici dokunuş aralığı: Xbox'ın uyarısı son girdiden ~10 dk sonra geliyor (günlüklerde uyarılar 10 dk 10 sn arayla).
    public static let keepAliveMs: Double = 240_000
    /// Uyarıdan sonra yinelenen dokunuşlar (uyarı anından ms).
    public static let retryMs: [Double] = [5_000, 15_000, 30_000, 60_000, 90_000]
    public static let defaultKickSeconds = 120

    private var lastPulseMs: Double?
    private var warningAtMs: Double?
    private var warningWindowMs: Double = 0
    private var retries = 0

    public init() {}

    /// El sıkışma tamam: önleyici dokunuşun sayacı başlar.
    public mutating func start(atMs: Double) {
        lastPulseMs = atMs
        warningAtMs = nil
        retries = 0
    }

    /// Boşta uyarısı geldi: dokunuş hemen gider (true).
    public mutating func warning(atMs: Double, secondsUntilKick: Int?) -> Bool {
        warningAtMs = atMs
        warningWindowMs = Double(secondsUntilKick ?? Self.defaultKickSeconds) * 1000
        retries = 0
        lastPulseMs = atMs
        return true
    }

    /// Xbox'ın titleinfo bildirimi: geri sayım sürerken oyun odağı gittiyse dokunuş yinelenir (true).
    public mutating func focus(_ focused: Bool, atMs: Double) -> Bool {
        guard !focused, warningPending(atMs: atMs) else { return false }
        lastPulseMs = atMs
        return true
    }

    /// Döngü turu: dokunuş zamanı geldiyse true.
    public mutating func tick(atMs: Double) -> Bool {
        guard let last = lastPulseMs else { return false }
        if let warningAt = warningAtMs {
            let since = atMs - warningAt
            if since >= warningWindowMs {
                warningAtMs = nil
            } else if retries < Self.retryMs.count, since >= Self.retryMs[retries] {
                while retries < Self.retryMs.count, since >= Self.retryMs[retries] { retries += 1 }
                lastPulseMs = atMs
                return true
            }
        }
        guard atMs - last >= Self.keepAliveMs else { return false }
        lastPulseMs = atMs
        return true
    }

    private func warningPending(atMs: Double) -> Bool {
        guard let warningAt = warningAtMs else { return false }
        return atMs - warningAt < warningWindowMs
    }
}
