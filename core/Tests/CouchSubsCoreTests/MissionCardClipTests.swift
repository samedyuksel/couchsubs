// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

/// Kartın açıklama satırı solundaki harita yazısıyla tek satır okununca (`MissionCard.clipped`, `spills`; CS-J2BUG2).
/// Ortak deneme dosyası Fixtures/mission-card-clip.json (Windows MissionCardClipTests.cs ve Android MissionCardClipTest.kt
/// aynı dosyayı okur).
final class MissionCardClipTests: XCTestCase {
    private struct Vectors: Decodable {
        struct Word: Decodable { let text: String; let box: [Double] }
        struct Line: Decodable { let text: String; let box: [Double]; let words: [Word]? }
        struct Case: Decodable { let name: String; let lines: [Line]; let title: String; let body: String; let bodyLeft: Double }
        let cases: [Case]
    }

    private static func box(_ b: [Double]) -> TextBox { TextBox(left: b[0], top: b[1], right: b[2], bottom: b[3]) }

    func testSharedVectors() throws {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("mission-card-clip.json")
        for vector in try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url)).cases {
            let lines = vector.lines.map { line in
                TextLine(line.text, box: Self.box(line.box), words: line.words?.map { TextWord($0.text, box: Self.box($0.box)) })
            }
            let cards = MissionCard.find(lines)
            XCTAssertEqual(cards.count, 1, vector.name)
            guard let card = cards.first else { continue }
            XCTAssertEqual(card.title.map { lines[$0].text }.joined(separator: " "), vector.title, vector.name)
            let groups = MissionCard.groups(card, lines)
            XCTAssertEqual(groups.count, 2, vector.name)
            guard groups.count == 2 else { continue }
            XCTAssertEqual(groups[1].paragraphs.joined(separator: " "), vector.body, vector.name)
            XCTAssertGreaterThanOrEqual(groups[1].box.left, vector.bodyLeft, vector.name)
            // Kart izi kırpılmış satırı açıklama (G) olarak yazar.
            let trace = MissionCard.trace(lines, cards: cards, groups: groups) ?? ""
            XCTAssertFalse(trace.contains("- \"VCI guarded"), vector.name)
        }
    }

    /// Aynı yazı kart dışındayken kırpılmaz: satırlar olduğu gibi kalır.
    func testClipNeedsAlignedRemainder() {
        let line = TextLine("VCI Little Haiti", box: TextBox(left: 0.49, top: 0.53, right: 0.64, bottom: 0.552),
                            words: [TextWord("VCI", box: TextBox(left: 0.49, top: 0.53, right: 0.52, bottom: 0.552)),
                                    TextWord("Little", box: TextBox(left: 0.524, top: 0.53, right: 0.566, bottom: 0.552)),
                                    TextWord("Haiti", box: TextBox(left: 0.572, top: 0.53, right: 0.64, bottom: 0.552))])
        XCTAssertNil(MissionCard.clipped(line, column: 0.548, slack: 0.011))
        XCTAssertEqual(MissionCard.clipped(line, column: 0.524, slack: 0.011)?.text, "Little Haiti")
    }
}
