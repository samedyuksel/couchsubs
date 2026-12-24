// SPDX-License-Identifier: AGPL-3.0-only

import CoreGraphics
import XCTest
@testable import CouchSubsCore

/// Kartta/menüde bir parça çevrilemeyince paketten ve sözlükten gelenler çizilir, çevrilemeyenin İngilizcesi örtülmez;
/// eksik parça artan aralıkla yeniden istenir (Windows: RegionPartialTests.cs, Android: RegionPartialTest.kt).
@MainActor
final class RegionPartialTests: XCTestCase {
    private final class Reader: TextReader, @unchecked Sendable {
        var lines: [TextLine] = []
        func read(_ image: CGImage) throws -> String { lines.map(\.text).joined(separator: "\n") }
        func readLines(_ image: CGImage, deep: Bool) throws -> Reading { Reading(lines: lines) }
    }

    private struct Down: Error, CustomStringConvertible { var description: String { "motor kapalı" } }

    private final class Translator: TextTranslator {
        var calls: [String] = []
        /// Bu yazılar çevrilemez; nil ise hiçbiri.
        var fails: ((String) -> Bool)?
        var hangNs: UInt64 = 0
        func translate(_ text: String) async throws -> String {
            calls.append(text)
            if hangNs > 0 { try? await Task.sleep(nanoseconds: hangNs) }
            if fails?(text) == true { throw Down() }
            return "TR: " + text
        }
    }

    private final class Server: RegionSending {
        /// Her gönderimde çizilen blokların çevirisi.
        var drawn: [[String]] = []
        func sendRegion(id: String, text: String, box: TextBox?, lineHeight: Double?) {
            sendRegion(id: id, text: text, box: box, lineHeight: lineHeight, icons: nil, blocks: nil)
        }
        func sendRegion(id: String, text: String, box: TextBox?, lineHeight: Double?, icons: [IconPlacement]?,
                        blocks: [ScreenTranslation.Item]?) {
            drawn.append(blocks?.map(\.translation) ?? [])
        }
        func clearRegions() {}
    }

    private let own = ExtraArea(id: "q", name: "Quest", region: ExtraAreaPreset.quest.region)
    private let auto = ExtraArea(id: "auto-1", name: ScreenTextDetector.areaName,
                                 region: CropRegion(top: 0.02, bottom: 0.4, left: 0.02, right: 0.4), auto: true)
    /// Üst satır pakette, alt satır değil.
    private let card = [TextLine("Go to the barn", box: TextBox(left: 0.1, top: 0.1, right: 0.6, bottom: 0.2)),
                        TextLine("Find the blacksmith", box: TextBox(left: 0.1, top: 0.6, right: 0.7, bottom: 0.7))]
    private let image = ScreenTextDetectorTests.image([UInt8](repeating: 10, count: 320 * 180 * 4), width: 320, height: 180)

    private var time = 0
    private let reader = Reader(), translator = Translator(), server = Server()

    private func watcher(pack: Bool = true) -> RegionWatcher {
        let watcher = RegionWatcher(reader: reader, translator: translator, server: server, clock: { [unowned self] in time })
        if pack { watcher.packLookup = { $0 == "Go to the barn" ? PackMatch(text: "Ahıra git", spoken: []) : nil } }
        reader.lines = card
        return watcher
    }

    func testRetryDelayGrowsToOneMinute() {
        XCTAssertEqual((1...7).map(RegionWatcher.partialRetry(afterFailures:)), [5_000, 10_000, 20_000, 40_000, 60_000, 60_000, 60_000])
    }

    func testReadyPartsAreDrawnAndTheMissingOneIsRetriedWithBackoff() async {
        for area in [own, auto] {
            time = 0
            server.drawn = []
            translator.calls = []
            translator.fails = { _ in true }
            let watcher = watcher()
            var logs: [String] = []
            watcher.onLog = { logs.append($0) }
            for _ in 0..<2 { await watcher.pass(image, areas: [area]) }
            XCTAssertEqual(server.drawn, [["Ahıra git"]], area.id)
            XCTAssertEqual(translator.calls, ["Find the blacksmith"], area.id)
            XCTAssertEqual(logs.filter { $0.contains("1 parça çevrilemedi") }.count, 1, area.id)
            // Beş dakika boyunca motor kapalı: istek 5, 15, 35, 75, 135, 195, 255. saniyelerde, kart yeniden gönderilmez.
            var asked: [Int] = []
            while time < 300_000 {
                time += 1_000
                let before = translator.calls.count
                await watcher.pass(image, areas: [area])
                if translator.calls.count > before { asked.append(time / 1_000) }
            }
            XCTAssertEqual(asked, [5, 15, 35, 75, 135, 195, 255], area.id)
            XCTAssertEqual(server.drawn, [["Ahıra git"]], area.id)
            // Motor düzelince ilk denemede kart tamamlanır, sonra yeniden sorulmaz.
            translator.fails = nil
            let before = translator.calls.count
            for _ in 0..<90 {
                time += 1_000
                await watcher.pass(image, areas: [area])
            }
            XCTAssertEqual(translator.calls.count, before + 1, area.id)
            XCTAssertEqual(server.drawn, [["Ahıra git"], ["Ahıra git", "TR: Find the blacksmith"]], area.id)
        }
    }

    /// Motorun çevirdiği parça da korunur; yeniden denemede yalnız eksik parça istenir.
    func testPartsFromTheEngineAreKept() async {
        for area in [own, auto] {
            time = 0
            server.drawn = []
            translator.calls = []
            translator.fails = { $0 == "Find the blacksmith" }
            let watcher = watcher(pack: false)
            for _ in 0..<2 { await watcher.pass(image, areas: [area]) }
            XCTAssertEqual(server.drawn, [["TR: Go to the barn"]], area.id)
            translator.fails = nil
            time += 5_000
            await watcher.pass(image, areas: [area])
            XCTAssertEqual(server.drawn.last, ["TR: Go to the barn", "TR: Find the blacksmith"], area.id)
            XCTAssertEqual(translator.calls, ["Go to the barn", "Find the blacksmith", "Find the blacksmith"], area.id)
        }
    }

    /// Hazır parçası olmayan kart eskisi gibi: hiçbir şey çizilmez, her turda yeniden denenir.
    func testCardWithoutReadyPartsKeepsTheOldBehaviour() async {
        translator.fails = { _ in true }
        let watcher = watcher(pack: false)
        for _ in 0..<4 { await watcher.pass(image, areas: [own]) }
        XCTAssertTrue(server.drawn.isEmpty)
        XCTAssertGreaterThanOrEqual(translator.calls.count, 3)
        translator.fails = nil
        await watcher.pass(image, areas: [own])
        XCTAssertEqual(server.drawn, [["TR: Go to the barn", "TR: Find the blacksmith"]])
    }

    /// Süresinde yanıt vermeyen motor da hazır parçaları bekletmez.
    func testTimeoutDrawsReadyParts() async {
        translator.hangNs = 30_000_000_000
        let watcher = watcher()
        watcher.translationTimeoutMs = 100
        for _ in 0..<2 { await watcher.pass(image, areas: [own]) }
        XCTAssertEqual(server.drawn, [["Ahıra git"]])
        translator.hangNs = 0
        time += 5_000
        await watcher.pass(image, areas: [own])
        XCTAssertEqual(server.drawn.last, ["Ahıra git", "TR: Find the blacksmith"])
    }
}
