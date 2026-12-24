// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

/// Ayarlar'daki "Uygulama Sürümü" satırı ve TV kartındaki "TV Uygulaması" satırı: sürüm okuma, sayısal karşılaştırma, günde bir
/// denetim.
final class StoreVersionTests: XCTestCase {
    private let bundle = "com.couchsubs.ios"

    private func reply(_ json: String) -> StoreVersion.Listing? {
        StoreVersion.listing(from: Data(json.utf8), bundleId: bundle)
    }

    func testLookupSendsOnlyTheBundleIdAndCountry() throws {
        let url = try XCTUnwrap(StoreVersion.lookupURL(bundleId: bundle))
        XCTAssertEqual(url.absoluteString, "https://itunes.apple.com/lookup?bundleId=com.couchsubs.ios&country=tr")
        XCTAssertNil(StoreVersion.lookupURL(bundleId: ""))
    }

    func testReadsVersionAndPageFromTheReply() {
        let listing = reply(#"{"resultCount":1,"results":[{"bundleId":"com.couchsubs.ios","version":"1.0.34","trackViewUrl":"https://apps.apple.com/tr/app/couchsubs/id1?uo=4"}]}"#)
        XCTAssertEqual(listing?.version, "1.0.34")
        XCTAssertEqual(listing?.page?.host, "apps.apple.com")
    }

    func testUnusableRepliesGiveNoVersion() {
        XCTAssertNil(reply(#"{"resultCount":0,"results":[]}"#))
        XCTAssertNil(reply(#"{"results":[{"bundleId":"com.other.app","version":"9.0"}]}"#))
        XCTAssertNil(reply(#"{"results":[{"bundleId":"com.couchsubs.ios"}]}"#))
        XCTAssertNil(reply(#"{"results":[{"bundleId":"com.couchsubs.ios","version":"yeni"}]}"#))
        XCTAssertNil(reply("<html>502</html>"))
    }

    func testForeignPageAddressIsDropped() {
        let listing = reply(#"{"results":[{"bundleId":"com.couchsubs.ios","version":"1.0.34","trackViewUrl":"http://example.com/x"}]}"#)
        XCTAssertEqual(listing, StoreVersion.Listing(version: "1.0.34", page: nil))
    }

    func testVersionsAreComparedAsNumbers() {
        XCTAssertEqual(StoreVersion.status(installed: "1.0.9", latest: "1.0.10"), .updateAvailable)
        XCTAssertEqual(StoreVersion.status(installed: "1.0.33", latest: "1.1"), .updateAvailable)
        XCTAssertEqual(StoreVersion.status(installed: "1.0.33", latest: "1.0.33"), .upToDate)
        XCTAssertEqual(StoreVersion.status(installed: "1.0", latest: "1.0.0"), .upToDate)
    }

    func testOlderStoreVersionCountsAsUpToDate() {
        XCTAssertEqual(StoreVersion.status(installed: "1.0.34", latest: "1.0.33"), .upToDate)
        XCTAssertEqual(StoreVersion.status(installed: "1.0.10", latest: "1.0.9"), .upToDate)
    }

    func testUnreadableVersionsGiveNoStatus() {
        XCTAssertNil(StoreVersion.status(installed: "", latest: "1.0.33"))
        XCTAssertNil(StoreVersion.status(installed: "1.0.33", latest: "1.x"))
        XCTAssertNil(StoreVersion.status(installed: "1..2", latest: "1.0.33"))
    }

    func testCheckedAtMostOnceADay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertFalse(StoreVersion.isFresh(checkedAt: nil, now: now))
        XCTAssertTrue(StoreVersion.isFresh(checkedAt: now.addingTimeInterval(-3600), now: now))
        XCTAssertFalse(StoreVersion.isFresh(checkedAt: now.addingTimeInterval(-StoreVersion.interval), now: now))
        XCTAssertFalse(StoreVersion.isFresh(checkedAt: now.addingTimeInterval(3600), now: now))
    }

    func testTVAppRowState() {
        XCTAssertEqual(TVAppRowState.of(missing: false, updateFound: false, installed: "0.9.150", bundled: "0.9.150"), .upToDate)
        XCTAssertEqual(TVAppRowState.of(missing: false, updateFound: false, installed: "0.9.149", bundled: "0.9.150"), .updateAvailable)
        XCTAssertEqual(TVAppRowState.of(missing: false, updateFound: true, installed: "0.9.0", bundled: "0.9.150"), .updateAvailable)
        XCTAssertEqual(TVAppRowState.of(missing: true, updateFound: false, installed: nil, bundled: "0.9.150"), .notInstalled)
        XCTAssertEqual(TVAppRowState.of(missing: false, updateFound: false, installed: nil, bundled: "0.9.150"), .unknown)
        XCTAssertEqual(TVAppRowState.of(missing: false, updateFound: false, installed: "0.9.150", bundled: nil), .unknown)
    }
}
