// SPDX-License-Identifier: AGPL-3.0-only

#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import CouchSubsCore
import Foundation
import XCTest

/// Oyunun dili İngilizce değilken İngilizceye özgü okuma kuralları (harf onarımı, "bozuk okuma" bekletmesi ve atması,
/// okunurluk) uygulanmaz: Fransızca "rien" "men" oluyor, Japonca "うん。" atılıyor, aksanlı her satır 0,8 sn bekliyordu.
/// Satırlar ortak deneme dosyasından (Fixtures/source-language.json; Windows SourceLanguageTests.cs ve Android
/// SourceLanguageTest.kt aynı dosyayı okur).
final class SourceLanguageTests: XCTestCase {
    private struct Vectors: Decodable {
        struct Line: Decodable {
            let language: String
            let source: String
            let asked: String
        }
        struct English: Decodable {
            let source: String
            let asked: String
        }
        let lines: [Line]
        let english: [English]
        let misread: [String]
    }

    private func vectors() throws -> Vectors {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("source-language.json")
        return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }

    func testEnglishRulesDoNotTouchOtherLanguages() throws {
        let vectors = try vectors()
        XCTAssertEqual(Set(vectors.lines.map(\.language)), ["fr", "es", "de", "ja"])
        for line in vectors.lines {
            XCTAssertEqual(OcrLetters.repair(line.source, english: false), line.source)
            XCTAssertFalse(Rereads.looksMisread(line.source, english: false), line.source)
            XCTAssertFalse(Rereads.discards(line.source, english: false), line.source)
        }
        XCTAssertEqual(OcrLetters.repair("Je ne vois rien."), "Je ne vois men.")
        for text in vectors.misread {
            XCTAssertTrue(Rereads.looksMisread(text), text)
            XCTAssertFalse(Rereads.looksMisread(text, english: false), text)
        }
    }

    #if canImport(CoreGraphics)
    /// Tek başına gelen satır hatta bozulmadan, kaybolmadan ve bozuk okuma beklemesi (0,8 sn) olmadan çevirmene gider.
    @MainActor
    func testLinesReachTheTranslatorUnchangedAndInTime() async throws {
        for line in try vectors().lines {
            let (asked, wait) = await requested([line.source], language: line.language, frames: 8, step: 100)
            XCTAssertEqual(asked, [line.asked], line.source)
            XCTAssertLessThanOrEqual(wait ?? .max, 500, line.source)
        }
    }

    /// Hızlı konuşmada (satır başına 0,6 sn) hiçbir satır, yerine yenisi gelince atılmaz.
    @MainActor
    func testQuickLinesAreNotLost() async throws {
        for (language, lines) in Dictionary(grouping: try vectors().lines, by: \.language) {
            let (asked, _) = await requested(lines.map(\.source), language: language, frames: 3, step: 200)
            for line in lines { XCTAssertTrue(asked.contains { $0.contains(line.asked) }, "\(language): \(line.source)") }
        }
    }

    /// İngilizce oyunda onarım sürer (varsayılan dil de İngilizcedir).
    @MainActor
    func testEnglishIsStillRepaired() async throws {
        for line in try vectors().english {
            let (english, _) = await requested([line.source], language: "en", frames: 12, step: 100)
            XCTAssertEqual(english, [line.asked])
            let (standard, _) = await requested([line.source], language: nil, frames: 12, step: 100)
            XCTAssertEqual(standard, [line.asked])
        }
    }

    /// Ekran yazısında kısa sözcük "anlamsız kırıntı" (StrayWord, İngilizce sözcük listesi) sayılıp çevrilmeden kalmaz.
    @MainActor
    func testShortScreenTextIsTranslatedInOtherLanguages() async {
        let image = ScreenTextDetectorTests.image([UInt8](repeating: 10, count: 320 * 180 * 4), width: 320, height: 180)
        let area = ExtraArea(id: "q", name: "Quest", region: ExtraAreaPreset.quest.region)
        for (language, asked) in [("fr", ["Clés"]), ("en", [])] {
            let reader = LanguageReader(), translator = LanguageTranslator()
            reader.reading = Reading(lines: [TextLine("Clés", box: TextBox(left: 0.1, top: 0.2, right: 0.9, bottom: 0.3))])
            let watcher = RegionWatcher(reader: reader, translator: translator, server: LanguageRegions(), sourceLanguage: language)
            for _ in 0..<2 { await watcher.pass(image, areas: [area]) }
            XCTAssertEqual(translator.requested, asked)
        }
    }

    /// Çevirmene giden yazılar ve ilk isteğe kadar geçen süre (ms).
    @MainActor
    private func requested(_ lines: [String], language: String?, frames: Int, step: Int) async -> ([String], Int?) {
        var time = 1000
        let image = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        let reader = LanguageReader(), translator = LanguageTranslator(), sender = LanguageSender()
        let pipeline = language.map {
            SubtitlePipeline(reader: reader, translator: translator, server: sender, clock: { time }, sourceLanguage: $0)
        } ?? SubtitlePipeline(reader: reader, translator: translator, server: sender, clock: { time })
        pipeline.findsPhone = false
        var first: Int?
        for text in lines + [""] {
            let width = min(0.6, 0.012 * Double(text.count))
            reader.reading = text.isEmpty ? .empty : Reading(lines: [TextLine(text,
                box: TextBox(left: 0.5 - width / 2, top: 0.45, right: 0.5 + width / 2, bottom: 0.75), confidence: 0.95)])
            for _ in 0..<(text.isEmpty ? 6 : frames) {
                await pipeline.process(image, region: CropRegion())
                await pipeline.waitForTranslations()
                if first == nil, !translator.requested.isEmpty { first = time - 1000 }
                time += step
            }
        }
        return (translator.requested, first)
    }
    #endif
}

#if canImport(CoreGraphics)
private final class LanguageReader: TextReader, @unchecked Sendable {
    var reading = Reading.empty
    func read(_ image: CGImage) throws -> String { reading.text }
    func readLines(_ image: CGImage, deep: Bool) throws -> Reading { reading }
}
private final class LanguageSender: SubtitleSending {
    func sendSubtitle(_ text: String, durationMs: Int, box: TextBox?, replaces: Bool) {}
    func clear() {}
}
private final class LanguageRegions: RegionSending {
    func sendRegion(id: String, text: String, box: TextBox?, lineHeight: Double?) {}
    func clearRegions() {}
}
private final class LanguageTranslator: TextTranslator {
    var requested: [String] = []
    /// Kaynağa benzeyen çeviri "zaten hedef dilde" sayılıp elenmesin.
    func translate(_ text: String) async throws -> String {
        requested.append(text)
        return "<" + text.reversed() + ">"
    }
}
#endif
