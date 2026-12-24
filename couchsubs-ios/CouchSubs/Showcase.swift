// SPDX-License-Identifier: AGPL-3.0-only
// Mağaza ve site ekran görüntülerinin vitrin durumu (scripts/ios-screenshots.sh): konsol ve TV bağlı, çeviri sürüyor, reklam
// ve uyarı yok. Yalnız hata ayıklama derlemesinde COUCHSUBS_SHOWCASE ile açılır; ağa, konsola ve TV'ye bağlanılmaz.
// Satırlar ve oyun görüntüsü deneme modununkidir (DemoScript, DemoFrames): bizim çizimimiz, bizim cümlelerimiz.

import CouchSubsCore
import CoreGraphics
import Foundation
import RemotePlay

enum Showcase {
    #if DEBUG
    /// "idle": kurulum bitmiş, boşta. "running": çeviri sürüyor. "connecting": başlatıldı, konsola bağlanıyor (yerleşim denetimi).
    private static let mode = ProcessInfo.processInfo.environment["COUCHSUBS_SHOWCASE"]
    static let on = mode != nil
    static let running = mode == "running"
    static let connecting = mode == "connecting"
    /// Sayfa sonundan açılır (COUCHSUBS_SCROLL=bottom): uzun sayfaların altı da görülsün.
    static let scrollsToEnd = ProcessInfo.processInfo.environment["COUCHSUBS_SCROLL"] == "bottom"
    static let tvAppVersion: String? = on ? "0.9.150" : nil

    static let console = ConsoleInfo(host: "192.168.1.103", name: "PS5-002", isAwake: true)
    static let tv = LGTV(name: ["tr": "Salon TV"][Bundle.main.preferredLocalizations.first ?? ""] ?? "Living Room TV", host: "192.168.1.50", brand: .lg)
    static let pairingCode = "48213907"
    static let game = "Grand Theft Auto VI"
    /// Paketler sayfası boş kalmasın diye birkaç paket (paketler depoda yok).
    static let packs = [("gta-6", game, 683_718), ("red-dead-redemption-2", "Red Dead Redemption 2", 195_421),
                        ("mafia-the-old-country", "Mafia: The Old Country", 18_064)]
        .map { GamePackLibrary.Info(id: $0.0, title: $0.1, entries: $0.2, builtIn: true) }
    /// En yenisi başta.
    static let lines: [DemoScript.Line] = [2, 1, 0, 6, 4, 9].map { DemoScript.lines[$0] }
    static var frame: CGImage? { DemoFrames.frame(line: 2) }
    #else
    static let on = false
    static let running = false
    static let scrollsToEnd = false
    static let tvAppVersion: String? = nil
    static var frame: CGImage? { nil }
    #endif
}
