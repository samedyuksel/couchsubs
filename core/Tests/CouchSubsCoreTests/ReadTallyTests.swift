// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

/// Otomatik alanın "yazı okunmadı" ret satırı (`ReadTally`, #1774): okunan satır sayısı, her süzgecin attığı satır ve ilk
/// iki atılan satır; aynı alan + aynı sayılar 15 sn'de bir. Ortak deneme dosyası Fixtures/read-tally.json (Windows
/// ReadTallyTests.cs ve Android ReadTallyTest.kt aynı dosyayı okur).
final class ReadTallyTests: XCTestCase {
    private struct Vectors: Decodable {
        struct Drop: Decodable { let filter: String; let text: String }
        struct Summary: Decodable { let name: String; let read: Int; let drops: [Drop]; let expected: String }
        struct Event: Decodable { let at: Int; let area: String; let counts: String; let due: Bool }
        let summaries: [Summary]
        let throttle: [Event]
    }

    private func vectors() throws -> Vectors {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("read-tally.json")
        return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }

    func testSharedSummaries() throws {
        for vector in try vectors().summaries {
            let tally = ReadTally(read: vector.read)
            for drop in vector.drops { tally.drop(drop.filter, drop.text) }
            XCTAssertEqual(tally.summary, vector.expected, vector.name)
        }
    }

    func testSharedThrottle() throws {
        let log = ReadTally.Log()
        for (i, event) in try vectors().throttle.enumerated() {
            XCTAssertEqual(log.due(area: event.area, counts: event.counts, now: event.at), event.due, "olay \(i)")
        }
    }

    /// Bütün satırları süzgeçlerde atılan otomatik alan: anahtar boş, döküm hangi süzgecin attığını söyler.
    @MainActor func testCandidateCountsWhatTheFiltersDropped() {
        let reading = Reading(lines: [
            TextLine("--", box: TextBox(left: 0.1, top: 0.1, right: 0.2, bottom: 0.15)),
            TextLine("12:00 pm", box: TextBox(left: 0.1, top: 0.3, right: 0.3, bottom: 0.35)),
        ])
        let candidate = RegionWatcher.candidate(reading, in: CropRegion(top: 0.2, bottom: 0.8, left: 0.2, right: 0.8), auto: true)
        XCTAssertTrue(candidate.key.isEmpty)
        XCTAssertEqual(candidate.tally.read, 2)
        XCTAssertTrue(candidate.tally.summary.hasPrefix("okunan 2: "), candidate.tally.summary)
    }
}
