// SPDX-License-Identifier: AGPL-3.0-only

@testable import CouchSubsCore
import XCTest

/// Xbox boşta koruması (#1826). Ortak deneme dosyası Fixtures/xbox-idle-guard.json (Android XboxIdleGuardTest ve Windows
/// scripts/xbox-idle-guard.test.js aynı dosyayı okur).
final class XboxIdleGuardTests: XCTestCase {
    func testPulsesMatchFixture() throws {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("xbox-idle-guard.json")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let cases = root["cases"] as! [[String: Any]]
        XCTAssertFalse(cases.isEmpty)
        for item in cases {
            var guardian = XboxIdleGuard()
            var pulses: [Double] = []
            for event in item["events"] as! [[String: Any]] {
                let at = (event["at"] as! NSNumber).doubleValue
                var pulse = false
                if event["start"] != nil {
                    guardian.start(atMs: at)
                } else if event["tick"] != nil {
                    pulse = guardian.tick(atMs: at)
                } else if event.keys.contains("warning") {
                    pulse = guardian.warning(atMs: at, secondsUntilKick: (event["warning"] as? NSNumber)?.intValue)
                } else if let focused = event["focused"] as? Bool {
                    pulse = guardian.focus(focused, atMs: at)
                }
                if pulse { pulses.append(at) }
            }
            let expected = (item["pulses"] as! [NSNumber]).map(\.doubleValue)
            XCTAssertEqual(pulses, expected, item["name"] as! String)
        }
    }

    func testTitleFocusIsReadFromTitleInfo() {
        // #1826/#1717 günlüklerindeki ileti: boşta uyarısından 0,1-0,3 sn sonra.
        let lost = "{\"content\":\"{\\\"focused\\\":false,\\\"state\\\":4,\\\"titleaumid\\\":\\\"RockstarGamesInc.28872443D20A7_k2ss7vbb13xte!GTAO\\\",\\\"titleid\\\":\\\"7952987a\\\"}\","
            + "\"cv\":\"a.1\",\"id\":\"{1B2C}\",\"target\":\"/streaming/properties/titleinfo\",\"type\":\"Message\"}"
        XCTAssertEqual(XboxChannels.titleFocus(lost), false)
        XCTAssertEqual(XboxChannels.titleFocus(lost.replacingOccurrences(of: "false", with: "true")), true)
        XCTAssertNil(XboxChannels.titleFocus("{\"content\":\"{\\\"layoutId\\\":\\\"\\\"}\",\"target\":\"/streaming/touchcontrols/showlayoutv2\",\"type\":\"Message\"}"))
        XCTAssertNil(XboxChannels.titleFocus("{\"type\":\"HandshakeAck\"}"))
        XCTAssertNil(XboxChannels.titleFocus("bozuk"))
    }
}
