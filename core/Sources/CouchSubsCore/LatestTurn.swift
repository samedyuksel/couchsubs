// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Aynı anda tek iş yapılırken gelen istekler: biri sürerken yalnız son gelen sıraya girer, araya girenler düşer. Serbest
/// alanda ilk seçim çevrilirken ikinci yer seçilince ikinci istek "meşgul" dönüyor, birincinin sonucu da eski sayılıp
/// atılıyordu; ekranda "Çevriliyor…" kalıyordu.
@MainActor
public final class LatestTurn {
    public private(set) var isBusy = false
    private var waiting: CheckedContinuation<Bool, Never>?

    public init() {}

    /// Sıra gelene kadar bekler. true: iş yapılabilir, bitince `leave()` çağrılmalı. false: daha yeni bir istek geldi.
    public func enter() async -> Bool {
        guard isBusy else {
            isBusy = true
            return true
        }
        waiting?.resume(returning: false)
        waiting = nil
        return await withCheckedContinuation { waiting = $0 }
    }

    /// Beklemeden girmeyi dener (kısayola üst üste basma); iş sürüyorsa false.
    public func tryEnter() -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        return true
    }

    /// İş bitti: bekleyen varsa sıra ona geçer.
    public func leave() {
        if let next = waiting {
            waiting = nil
            next.resume(returning: true)
        } else {
            isBusy = false
        }
    }
}
