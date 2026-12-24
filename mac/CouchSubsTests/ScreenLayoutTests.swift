// SPDX-License-Identifier: AGPL-3.0-only

import CouchSubsCore
import SwiftUI
import XCTest
@testable import CouchSubs

/// Ekran düzeni: "TV Uygulaması" satırı yalnız bilineni gösterir, ana ekran düğmeleri genişliği yazıya göre paylaşır.
final class ScreenLayoutTests: XCTestCase {
    private func row(state: TVAppState = .unknown, outdated: TVAppOutdated? = nil, stale: Bool = false, missing: Bool = false,
                     running: String? = nil, installed: String? = nil, canInstall: Bool = true, connected: Bool = false) -> TVAppRow {
        TVAppRow.make(state: state, outdated: outdated, stale: stale, missing: missing, running: running, installed: installed,
                      canInstall: canInstall, connected: connected)
    }

    func testOutdatedTVAppOffersTheUpdate() {
        let outdated = TVAppOutdated(installed: "0.9.140", bundled: "0.9.149")
        XCTAssertEqual(row(outdated: outdated, running: "0.9.140", connected: true),
                       TVAppRow(version: "0.9.140", status: .updateAvailable, action: .update))
        // Bu Mac'te paket yoksa kurulacak bir şey de yok.
        XCTAssertNil(row(outdated: outdated, canInstall: false).action)
    }

    /// Google Play kopyası TV'deki Play Store'dan güncellenir; Mac kurmayı önermez.
    func testPlayCopyIsUpdatedOnTheTV() {
        let play = row(outdated: TVAppOutdated(installed: "0.9.140", bundled: "0.9.149", fromPlay: true), connected: true)
        XCTAssertEqual(play, TVAppRow(version: "0.9.140", status: .updateAvailable, action: nil, fromPlay: true))
    }

    func testCurrentTVApp() {
        XCTAssertEqual(row(running: "0.9.149", connected: true), TVAppRow(version: "0.9.149", status: .upToDate, action: nil))
        XCTAssertEqual(row(state: .upToDate(version: "0.9.149")), TVAppRow(version: "0.9.149", status: .upToDate, action: .reinstall))
        // Paket yoksa karşılaştırılamaz: yalnız sürüm.
        XCTAssertEqual(row(running: "0.9.149", canInstall: false, connected: true), TVAppRow(version: "0.9.149", status: nil, action: nil))
    }

    /// Bilinmeyen durum uydurulmaz: kayıtlı sürüm yazılır, durum boş kalır; "kurulu değil" yalnız TV öyle dediyse.
    func testUnknownStateIsNotGuessed() {
        XCTAssertEqual(row(installed: "0.9.149"), TVAppRow(version: "0.9.149", status: nil, action: .reinstall))
        XCTAssertEqual(row(), TVAppRow(version: nil, status: nil, action: .reinstall))
        XCTAssertEqual(row(missing: true), TVAppRow(version: nil, status: .notInstalled, action: .install))
        XCTAssertNil(row(missing: true, installed: "0.9.149").status)
        XCTAssertNotEqual(row(missing: true, connected: true).status, .notInstalled)
    }

    func testButtonsShareTheWidthByTheirText() {
        // Kalan yer eşit paylaşılır: hiçbir düğme yazısından dar kalmaz.
        XCTAssertEqual(DSButtonRow.widths(ideal: [160, 200, 120], available: 600), [200, 240, 160])
        // Sığmazsa hepsi aynı oranda daralır, satır taşmaz.
        XCTAssertEqual(DSButtonRow.widths(ideal: [200, 200, 400], available: 400), [100, 100, 200])
        XCTAssertEqual(DSButtonRow.widths(ideal: [], available: 400), [])
        XCTAssertEqual(DSButtonRow.widths(ideal: [100, 100], available: 0), [0, 0])
    }
}
