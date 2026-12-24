// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

final class RelaunchHandoffTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)

    func testNewCopyWaitsForTheOldOne() {
        let marker = RelaunchHandoff.marker(pid: 512, now: now)
        XCTAssertEqual(RelaunchHandoff.waitsFor(marker, own: 600, now: now.addingTimeInterval(4)), 512)
    }

    func testOrdinaryLaunchDoesNotWait() {
        XCTAssertNil(RelaunchHandoff.waitsFor(nil, own: 600, now: now))
        let marker = RelaunchHandoff.marker(pid: 512, now: now)
        XCTAssertNil(RelaunchHandoff.waitsFor(marker, own: 600, now: now.addingTimeInterval(RelaunchHandoff.freshSeconds + 1)))
        XCTAssertNil(RelaunchHandoff.waitsFor(marker, own: 600, now: now.addingTimeInterval(-60)))
        // Yeniden açma tutmadı, kaydı yazan kopyanın kendisi sürüyor.
        XCTAssertNil(RelaunchHandoff.waitsFor(marker, own: 512, now: now))
        XCTAssertNil(RelaunchHandoff.waitsFor(["pid": 512], own: 600, now: now))
    }
}
