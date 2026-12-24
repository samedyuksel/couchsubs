// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

@MainActor
final class LatestTurnTests: XCTestCase {
    /// Biri sürerken gelenlerden yalnız sonuncusu sırasını bekler; araya giren vazgeçer.
    func testOnlyTheLastWaiterGetsTheTurn() async {
        let turn = LatestTurn()
        let started = await turn.enter()
        XCTAssertTrue(started)

        let second = Task { await turn.enter() }
        await Task.yield()
        let third = Task { await turn.enter() }
        let secondResult = await second.value
        XCTAssertFalse(secondResult)

        turn.leave()
        let thirdResult = await third.value
        XCTAssertTrue(thirdResult)
        XCTAssertTrue(turn.isBusy)
        turn.leave()
        XCTAssertFalse(turn.isBusy)
    }

    /// Kısayola üst üste basılınca ikinci iş başlamaz ve sıraya da girmez.
    func testTryEnterDoesNotWait() {
        let turn = LatestTurn()
        XCTAssertTrue(turn.tryEnter())
        XCTAssertFalse(turn.tryEnter())
        turn.leave()
        XCTAssertTrue(turn.tryEnter())
    }
}
