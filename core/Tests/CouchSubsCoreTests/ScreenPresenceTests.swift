// SPDX-License-Identifier: AGPL-3.0-only

@testable import CouchSubsCore
import CoreGraphics
import Foundation
import XCTest

/// Ekran yazısı çevirisinin takibi (`ScreenPresence`): özgün yazı kalkınca çeviri aynı karede kalkar, titreme yok. Ortak
/// deneme dosyası Fixtures/screen-presence.json (Windows ScreenPresenceTests.cs ve Android ScreenPresenceTest.kt aynı vakalar).
final class ScreenPresenceTests: XCTestCase {
    static func item(_ source: String, tracked: Bool, left: Double = 0.1) -> ScreenTranslation.Item {
        var item = ScreenTranslation.Item(source: source, translation: "TR " + source,
                                          box: TextBox(left: left, top: 0.1, right: left + 0.2, bottom: 0.15), lineHeight: 0.04)
        item.style = PhoneTextStyle(background: "#1E1E1E", foreground: "#E6E6E6")
        item.look = TextLook(bold: false, condensed: false, align: .left, upper: true, flat: true)
        item.bubble = !tracked
        return item
    }

    func testSharedPresenceVectors() throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/screen-presence.json")
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: source)) as! [String: Any]
        for vector in fixture["cases"] as! [[String: Any]] {
            let name = vector["name"] as! String
            let items = (vector["items"] as! [[String: Any]]).enumerated().map { i, entry in
                Self.item(entry["source"] as! String, tracked: entry["tracked"] as! Bool, left: 0.1 + 0.25 * Double(i))
            }
            var presence = ScreenPresence()
            let oneShot = vector["oneShot"] as? Int ?? 0
            for (f, frame) in (vector["frames"] as! [[String: Any]]).enumerated() {
                let patches = frame["patches"] as! [Any]
                let got = presence.visible(items, oneShot: oneShot, at: frame["t"] as! Int) { box in
                    let index = items.firstIndex { $0.box == box }!
                    return patches[index] as? [Int]
                }
                XCTAssertEqual(got, frame["expect"] as! [Bool], "\(name) #\(f)")
            }
        }
    }

    static let text = (0..<(ScreenPresence.cols * ScreenPresence.rows)).map { $0 % 5 == 0 ? 230 : 30 }
    static let other = (0..<(ScreenPresence.cols * ScreenPresence.rows)).map { $0 % 7 < 2 ? 230 : 30 }
    static let flat = [Int](repeating: 30, count: text.count)

    /// Sunucu: "Ekranı çevir" öğeleri tek öğenin izi kaçınca kalkmaz (çoğu yerinde); çoğunluk 1 sn bozuk kalınca bozuk
    /// olanlar aynı karede düşer, geri gelince döner (CS-K8SY6V). Günlük satırı nedeni taşır. Kareler 5/sn (200 ms arayla).
    func testServerDropsScreenTranslationsOnlyWithTheMajority() {
        var lines: [String] = []
        let server = SubtitleServer(port: 0)
        server.presenceDrops = DropLog(sink: { lines.append($0) })
        var events: [[ScreenTranslation.Item]] = []
        server.onEvent = { event in if case let .screen(_, _, items) = event { events.append(items) } }
        let items = [Self.item("MAP", tracked: true), Self.item("BRIEF", tracked: true, left: 0.4),
                     Self.item("EXIT", tracked: true, left: 0.7)]
        var time = 0
        func frame(_ patch: (TextBox) -> [Int]?) {
            server.observe(at: time, patch: patch)
            time += 200
        }
        server.sendScreen(items, durationMs: 10_000)
        frame { _ in Self.text }
        XCTAssertEqual(events.count, 1)
        // Yalnız MAP'in izi kaçtı (karanlıkta düz): kalmaz.
        for _ in 0..<8 { frame { box in box.left < 0.3 ? Self.flat : Self.text } }
        XCTAssertEqual(events.count, 1)
        // MAP ve BRIEF bozuk: 0,8 sn'de hâlâ yerinde, 1 sn'de ikisi birlikte kalkar.
        for _ in 0..<4 { frame { box in box.left < 0.6 ? Self.other : Self.text } }
        XCTAssertEqual(events.count, 1)
        frame { box in box.left < 0.6 ? Self.other : Self.text }
        XCTAssertEqual(events.last?.map(\.source), ["EXIT"])
        XCTAssertTrue(lines.contains { $0.contains("çoğunluk 2/3, 1000 ms, 5 kare; ilinti") && $0.contains("iz sapması") }, "\(lines)")
        // Aynı çeviriler yeniden gönderilse de (süre uzatma) kalkan öğe dönmez; yazı geri gelince döner.
        server.sendScreen(items, durationMs: 10_000)
        XCTAssertEqual(events.last?.map(\.source), ["EXIT"])
        frame { _ in Self.text }
        frame { _ in Self.text }
        XCTAssertEqual(events.last?.map(\.source), ["MAP", "BRIEF", "EXIT"])
    }

    /// Bütün "Ekranı çevir" öğeleri kalkınca çeviri biter: `onScreenGone` bir kez çağrılır, yazı geri gelse de eski çeviri
    /// dönmez (düğme yeniden "Ekranı çevir"; CS-K8SY6V).
    func testServerEndsScreenTranslationWhenEveryItemLeft() {
        let server = SubtitleServer(port: 0)
        var events: [[ScreenTranslation.Item]] = []
        var gone = 0
        server.onEvent = { event in if case let .screen(_, _, items) = event { events.append(items) } }
        server.onScreenGone = { gone += 1 }
        server.sendScreen([Self.item("MAP", tracked: true), Self.item("BRIEF", tracked: true, left: 0.4)], durationMs: 10_000)
        server.observe(at: 0) { _ in Self.text }
        for step in 1...5 { server.observe(at: step * 200) { _ in Self.other } }
        XCTAssertEqual(events.last?.map(\.source), [])
        XCTAssertEqual(gone, 1)
        for step in 6...9 { server.observe(at: step * 200) { _ in Self.text } }
        XCTAssertEqual(events.last?.map(\.source), [])
        XCTAssertEqual(gone, 1)
    }

    /// Sunucu her karede çağrılıyor: 20 kare/sn akışta da "Ekranı çevir" öğeleri 1 sn bozuk kalmadan kalkmaz (5 kare
    /// 0,25 sn ediyordu, CS-5NXRMB); 5 kare/sn akışta aynı anda kalkar.
    func testServerKeepsScreenTranslationForOneSecondAtAnyFrameRate() {
        for fps in [20, 5] {
            let server = SubtitleServer(port: 0)
            var events: [[ScreenTranslation.Item]] = []
            server.onEvent = { event in if case let .screen(_, _, items) = event { events.append(items) } }
            server.sendScreen([Self.item("MAP", tracked: true)], durationMs: 10_000)
            server.observe(at: 0) { _ in Self.text }
            let step = 1000 / fps
            var time = step
            while time < 1000 {
                server.observe(at: time) { _ in Self.other }
                time += step
            }
            XCTAssertEqual(events.count, 1, "\(fps) kare/sn: 1 sn dolmadan kalktı")
            server.observe(at: 1000) { _ in Self.other }
            XCTAssertEqual(events.last?.map(\.source), [], "\(fps) kare/sn: 1 sn'de kalkmadı")
        }
    }

    /// Ek alan blokları (otomatik ekran yazısı) eskisi gibi: yazı kalkınca aynı karede düşer.
    func testServerDropsRegionBlockOnTheSameFrame() {
        let server = SubtitleServer(port: 0)
        var regions: [[ScreenTranslation.Item]] = []
        server.onEvent = { event in if case let .screenText(_, items) = event { regions.append(items) } }
        let blocks = [Self.item("MAP", tracked: true), Self.item("BRIEF", tracked: true, left: 0.4)]
        server.sendRegion(id: "auto-1", text: "TR", box: nil, lineHeight: nil, icons: nil, blocks: blocks)
        server.observe(at: 0) { _ in Self.text }
        server.observe(at: 50) { box in box.left < 0.3 ? Self.flat : Self.text }
        XCTAssertEqual(regions.last?.map(\.source), ["BRIEF"])
    }

    /// Ek alan yolu (`sendRegion`): takip kararını verdikten sonra, olayı göndermeden önce alan kaldırılırsa eski çeviri
    /// yeniden gönderilmez (#1385: kitap kapandıktan sonra çeviri dakikalarca TV'de kaldı; gönderici onu 5 sn'de bir `keep`
    /// ile yeniliyordu, TV'nin 15 sn'lik ömrü hiç dolmuyordu). Windows ve Android aynı vaka.
    func testClearedRegionIsNotRedrawnByPresence() {
        let server = SubtitleServer(port: 0)
        var events: [String] = []
        server.onEvent = { event in
            switch event {
            case .screenText(let id, let items): events.append("\(id): " + items.map(\.source).joined(separator: ", "))
            case .region(let id, let text, _): events.append("\(id): \(text)")
            case .regionClear: events.append("temiz")
            default: break
            }
        }
        var clear: () -> Void = {}
        server.presenceDrops = DropLog(sink: { _ in clear() })
        func send(_ items: [ScreenTranslation.Item]) {
            server.sendRegion(id: "auto-1", text: "TR", box: items[0].box, lineHeight: 0.04, icons: nil, blocks: items)
        }
        let gone: (TextBox) -> [Int]? = { $0.left < 0.3 ? Self.flat : Self.text }
        send([Self.item("MAP", tracked: true), Self.item("BRIEF", tracked: true, left: 0.4)])
        server.observe(at: 0) { _ in Self.text }
        XCTAssertEqual(server.liveRegionIds, ["auto-1"])
        // Takip MAP'in kalktığını gördü; olayı göndermeden önce ekran yazısı izleyicisi alanı kaldırdı.
        clear = { server.sendRegion(id: "auto-1", text: "", box: nil) }
        server.observe(at: 200, patch: gone)
        XCTAssertEqual(server.liveRegionIds, [])
        XCTAssertEqual(events.last, "auto-1: ")
        // Bütün alanlar kaldırılırsa da aynı.
        clear = {}
        send([Self.item("2 MAP", tracked: true), Self.item("2 BRIEF", tracked: true, left: 0.4)])
        server.observe(at: 400) { _ in Self.text }
        clear = { server.clearRegions() }
        server.observe(at: 600, patch: gone)
        XCTAssertEqual(server.liveRegionIds, [])
        XCTAssertEqual(events.last, "temiz")
        // Alan arada yeni çeviriyle gönderildiyse eskisi onun yerine geçmez.
        clear = {}
        send([Self.item("3 MAP", tracked: true), Self.item("3 BRIEF", tracked: true, left: 0.4)])
        server.observe(at: 800) { _ in Self.text }
        clear = { send([Self.item("EXIT", tracked: true, left: 0.7)]) }
        server.observe(at: 1000, patch: gone)
        XCTAssertEqual(events.last, "auto-1: EXIT")
    }

    func testNoteFormat() {
        XCTAssertEqual(ScreenPresence.note(kind: "çoğunluk 2/3, 1000 ms, 5 kare", score: 0.123, deviation: 3.44),
                       "çoğunluk 2/3, 1000 ms, 5 kare; ilinti 0,12, iz sapması 3,4")
        XCTAssertEqual(ScreenPresence.note(kind: nil, score: nil, deviation: 0), "ilinti yok, iz sapması 0,0")
    }
}
