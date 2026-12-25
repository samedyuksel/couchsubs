// SPDX-License-Identifier: AGPL-3.0-only

import CoreGraphics
import XCTest
@testable import CouchSubsCore

/// Sahipsiz ek alan kutusu (#1385: GTA 6'da kitap kapandıktan sonra çevirisi dakikalarca TV'de kaldı). İzleyicinin bilmediği
/// kutuyu kimse kaldırmıyor, gönderici de 5 sn'de bir `keep` ile yenilediği için TV'nin 15 sn'lik ömrü hiç dolmuyordu.
/// Windows OrphanRegionTests.cs ve Android OrphanRegionTest.kt aynı vakalar; takip yarışı ScreenPresenceTests'te.
@MainActor
final class OrphanRegionTests: XCTestCase {
    private final class Reader: TextReader, @unchecked Sendable {
        var lines: [TextLine] = []
        func read(_ image: CGImage) throws -> String { lines.map(\.text).joined(separator: "\n") }
        func read(_ image: CGImage, deep: Bool) throws -> String { try read(image) }
        func readLines(_ image: CGImage, deep: Bool) throws -> Reading { Reading(lines: lines) }
    }

    private final class Translator: TextTranslator {
        var before: @MainActor () -> Void = {}
        func translate(_ text: String) async throws -> String {
            await before()
            return "Çeviri: " + text.lowercased()
        }
    }

    /// Kutuları tutan ama emniyeti (`retainRegions`) bilmeyen TV: kaldırmayı izleyicinin kendisi yapmalı.
    private final class TV: RegionSending {
        var shown: [String: String] = [:]
        func sendRegion(id: String, text: String, box: TextBox?, lineHeight: Double?) { shown[id] = text.isEmpty ? nil : text }
        func clearRegions() { shown = [:] }
    }

    private let auto = ExtraArea(id: "auto-1", name: ScreenTextDetector.areaName,
                                 region: CropRegion(top: 0, bottom: 1, left: 0, right: 1), auto: true)
    private let own = ExtraArea(id: "quest", name: "Quest", region: CropRegion(top: 0, bottom: 1, left: 0, right: 1))
    private static let rows = ["Resume the game", "Leave the city"]

    private static func row(_ index: Int) -> TextBox {
        TextBox(left: 20 / 400.0, top: Double(20 + 40 * index) / 300.0, right: 200 / 400.0, bottom: Double(50 + 40 * index) / 300.0)
    }

    /// Koyu panelde iki satır, seçili satır ters renk (`DenseMenuTests` ile aynı çizim).
    private static func menu(_ selected: Int) -> CGImage {
        var pixels = [UInt8](repeating: 255, count: 400 * 300 * 4)
        for y in 0..<300 {
            for x in 0..<400 {
                let row = (y - 20) / 40
                let inRow = y >= 20 && (y - 20) % 40 < 30 && row < rows.count && (20..<200).contains(x)
                let chosen = inRow && row == selected
                let ink = inRow && (10..<20).contains((y - 20) % 40) && x % 6 < 2
                let value: UInt8 = chosen ? (ink ? 20 : 225) : ink ? 235 : 30
                let p = (y * 400 + x) * 4
                (pixels[p], pixels[p + 1], pixels[p + 2]) = (value, value, value)
            }
        }
        return ScreenTextDetectorTests.image(pixels, width: 400, height: 300)
    }

    private static func lines(_ indices: [Int] = [0, 1]) -> [TextLine] { indices.map { TextLine(rows[$0], box: row($0)) } }

    /// Çeviri beklenirken telefon açıldı (alan bırakıldı): geç gelen çeviri çizilmez.
    func testLateTranslationIsNotDrawnAfterThePhoneOpened() async {
        let reader = Reader(), translator = Translator(), tv = TV()
        reader.lines = Self.lines()
        let watcher = RegionWatcher(reader: reader, translator: translator, server: tv)
        translator.before = { [weak watcher] in watcher?.clearScreenText() }
        for _ in 0..<2 { await watcher.pass(Self.menu(0), areas: [auto]) }
        XCTAssertEqual(tv.shown, [:])
        // Telefon açıkken alan önerilmez; kapanınca yeniden okunur ve bu kez çizilir.
        translator.before = {}
        await watcher.pass(Self.menu(0), areas: [])
        for _ in 0..<2 { await watcher.pass(Self.menu(0), areas: [auto]) }
        XCTAssertEqual(Set(tv.shown.keys), ["auto-1"])
    }

    /// Seçim kaydında yerinde kalan satır yeni okumayı beklerken alan kalktı: kutusu da kalkar.
    func testKeptRowsAreClearedWhenTheAreaIsDropped() async {
        let reader = Reader(), tv = TV()
        reader.lines = Self.lines()
        let watcher = RegionWatcher(reader: reader, translator: Translator(), server: tv)
        var log: [String] = []
        watcher.onLog = { log.append($0) }
        for _ in 0..<2 { await watcher.pass(Self.menu(0), areas: [own]) }
        XCTAssertEqual(Set(tv.shown.keys), ["quest"])
        // Seçim çubuğu ikinci satıra indi, ilk satır o karede okunamadı: çevirileri yerinde kalır, bütün okuma doğrulanacak.
        reader.lines = Self.lines([1])
        await watcher.pass(Self.menu(1), areas: [own])
        XCTAssertTrue(log.contains { $0.contains("seçim kaydı") && $0.contains("yerinde kaldı") }, "\(log)")
        XCTAssertEqual(Set(tv.shown.keys), ["quest"])
        await watcher.pass(Self.menu(1), areas: [])
        XCTAssertEqual(tv.shown, [:])
    }

    /// Emniyet: göndericide izleyicinin bilmediği kutu turun sonunda kalkar; bildiği kutu ve telefon kartı kalır.
    func testBoxUnknownToTheWatcherIsRemovedAtTheEndOfThePass() async {
        let reader = Reader(), server = SubtitleServer(port: 0)
        reader.lines = Self.lines()
        let watcher = RegionWatcher(reader: reader, translator: Translator(), server: server)
        var log: [String] = []
        watcher.onLog = { log.append($0) }
        let box = TextBox(left: 0.5, top: 0.5, right: 0.7, bottom: 0.6)
        server.sendRegion(id: "game-phone", text: "Alo", box: box, lineHeight: 0.03)
        server.sendRegion(id: "auto-9", text: "Eski çeviri", box: box, lineHeight: 0.03)
        for _ in 0..<2 { await watcher.pass(Self.menu(0), areas: [auto]) }
        XCTAssertEqual(server.liveRegionIds, ["auto-1", "game-phone"])
        XCTAssertEqual(log.filter { $0 == "ek alan: sahipsiz kalan kutu kaldırıldı (auto-9)" }.count, 1, "\(log)")
        // Oturum biterken izleyicinin hiç kutusu yoksa da sahipsiz kutu kalmaz.
        RegionWatcher(reader: reader, translator: Translator(), server: server).reset()
        XCTAssertEqual(server.liveRegionIds, ["game-phone"])
    }

    /// Çizim ayarı değişince kilit gösterdiklerini unutuyor; alan sonra kalkınca kutusu da kalkar.
    func testBoxIsRemovedAfterTheDrawingSettingChanged() async {
        let reader = Reader(), server = SubtitleServer(port: 0)
        reader.lines = Self.lines()
        let watcher = RegionWatcher(reader: reader, translator: Translator(), server: server)
        for _ in 0..<2 { await watcher.pass(Self.menu(0), areas: [auto]) }
        XCTAssertEqual(server.liveRegionIds, ["auto-1"])
        watcher.writesBeside.toggle()
        await watcher.pass(Self.menu(0), areas: [])
        XCTAssertEqual(server.liveRegionIds, [])
    }
}
