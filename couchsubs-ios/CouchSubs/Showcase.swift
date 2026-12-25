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
    /// Sayfa bu bölümden açılır (COUCHSUBS_SCROLL=look: Altyazı › Görünüm).
    static let scrollTarget = scrollsToEnd ? nil : ProcessInfo.processInfo.environment["COUCHSUBS_SCROLL"]
    static let tvAppVersion: String? = on ? "0.9.150" : nil

    static let console = ConsoleInfo(host: "192.168.1.103", name: "PS5-002", isAwake: true)
    static let tv = LGTV(name: ["tr": "Salon TV"][Bundle.main.preferredLocalizations.first ?? ""] ?? "Living Room TV", host: "192.168.1.50", brand: .lg)
    static let pairingCode = "48213907"
    /// "Başka bir cihazda göster" adresi: gerçek ağ adresi ve anahtar görüntüye girmesin.
    static let secondScreen: String? = on ? "http://192.168.1.20:8787/view?k=demo" : nil
    /// Oynanan oyun, paketler ve konuşanlar dört platformun vitrininde aynı.
    static let game = "Grand Theft Auto VI"
    /// Yayındaki paketlerin adı ve satır sayısı (paketler depoda yok).
    static let packs = [("gta-6", game, 683_718), ("red-dead-redemption-2", "Red Dead Redemption 2", 195_421), ("gta-v", "Grand Theft Auto V", 190_566),
                        ("call-of-duty-modern-warfare-2019", "Call of Duty: Modern Warfare (2019)", 51_130),
                        ("assassins-creed-shadows", "Assassin's Creed Shadows", 39_615), ("elden-ring", "Elden Ring + Shadow of the Erdtree", 37_951),
                        ("mafia-the-old-country", "Mafia: The Old Country", 18_064), ("hogwarts-legacy", "Hogwarts Legacy", 8_621)]
        .map { GamePackLibrary.Info(id: $0.0, title: $0.1, entries: $0.2, builtIn: true) }
    /// Örnek konuşma, en yenisi başta: deneme modunun satırları, iki konuşanla.
    static let lines = [2, 1, 0, 6, 4, 9].enumerated().map { index, line in
        let speaker = index % 2 == 0 ? speakers.0 : speakers.1, text = DemoScript.lines[line]
        return (english: speaker + ": " + text.english, turkish: speaker + ": " + text.turkish)
    }
    static let speakers = (String("Lucia"), String("Jason"))
    /// Altyazı önizlemesinin satırları (Ayarlar › Altyazı).
    static let preview: [(who: String, text: String)]? = !on ? nil : [
        (speakers.1, String(DemoScript.lines[5].turkish.prefix { $0 != "." }) + "."), (speakers.0, DemoScript.lines[2].turkish),
        (speakers.1, DemoScript.lines[6].turkish)]
    static var frame: CGImage? { DemoFrames.frame(line: 2) }
    #else
    static let on = false
    static let running = false
    static let scrollsToEnd = false
    static let scrollTarget: String? = nil
    static let secondScreen: String? = nil
    static let tvAppVersion: String? = nil
    static let preview: [(who: String, text: String)]? = nil
    static var frame: CGImage? { nil }
    #endif
}
