// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

/// Harita açıkken kartın başlıksız okunan açıklaması görevdir (`ScreenTextKind.isMapCardText`, CS-8H8GWC). Ortak deneme
/// dosyası Fixtures/map-card-kind.json (Windows MapCardKindTests.cs ve Android MapCardKindTest.kt aynı dosyayı okur).
final class MapCardKindTests: XCTestCase {
    private struct Vectors: Decodable {
        struct Case: Decodable { let name: String; let map: Bool; let expected: String; let paragraphs: [String]; let box: [Double] }
        let cases: [Case]
        let objectiveVerbs: [String]
    }

    private static func kind(_ name: String) -> ScreenTextKind? {
        switch name {
        case "PHONE": .phone
        case "MISSION": .mission
        case "HELP": .help
        case "MENU": .menu
        case "OTHER": .other
        default: nil
        }
    }

    func testSharedVectors() throws {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("map-card-kind.json")
        let vectors = try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
        // Görev fiilleri dört platformda aynı liste (CS-J2BUG2).
        XCTAssertEqual(ScreenTextKind.objectiveVerbs, Set(vectors.objectiveVerbs))
        for vector in vectors.cases {
            let box = TextBox(left: vector.box[0], top: vector.box[1], right: vector.box[2], bottom: vector.box[3])
            XCTAssertEqual(ScreenTextKind.of(paragraphs: vector.paragraphs, box: box, map: vector.map), Self.kind(vector.expected),
                           vector.name)
        }
    }
}
