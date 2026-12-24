// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

final class HomeIssueTests: XCTestCase {
    private func signs(_ change: (inout HomeIssue.Signs) -> Void) -> HomeIssue.Signs {
        var signs = HomeIssue.Signs()
        signs.running = true
        change(&signs)
        return signs
    }

    func testTranslatorDoesNotHidePictureReadingOrTV() {
        XCTAssertEqual(HomeIssue.first(signs { $0.translatorMissing = true; $0.pictureStopped = true }), .pictureStopped)
        XCTAssertEqual(HomeIssue.first(signs { $0.translatorMissing = true; $0.readingStuck = true }), .readingStuck)
        XCTAssertEqual(HomeIssue.first(signs { $0.translatorMissing = true; $0.readingFailed = true }), .readingFailed)
        XCTAssertEqual(HomeIssue.first(signs { $0.translatorMissing = true; $0.readingRescued = true }), .readingRescued)
        XCTAssertEqual(HomeIssue.first(signs { $0.translatorMissing = true; $0.tvMissing = true }), .tvNotConnected)
        XCTAssertEqual(HomeIssue.first(signs { $0.translatorMissing = true; $0.areaEmpty = true }), .translator)
    }

    /// Ekran Kaydı izni yokken "görüntü gelmiyor, Wi-Fi'ı denetleyin" denmez.
    func testMissingScreenPermissionComesBeforeStoppedPicture() {
        XCTAssertEqual(HomeIssue.first(signs { $0.screenPermissionMissing = true; $0.pictureStopped = true }), .screenPermission)
    }

    func testIdleAppOnlyShowsTheTranslator() {
        var idle = signs { $0.pictureStopped = true; $0.tvMissing = true; $0.areaEmpty = true }
        idle.running = false
        XCTAssertNil(HomeIssue.first(idle))
        idle.translatorMissing = true
        XCTAssertEqual(HomeIssue.first(idle), .translator)
    }

    func testDemoAndHealthySessionShowNothing() {
        XCTAssertNil(HomeIssue.first(signs { $0.demo = true; $0.translatorMissing = true; $0.pictureStopped = true }))
        XCTAssertNil(HomeIssue.first(signs { _ in }))
    }

    // MARK: - Çeviri uyarısı

    func testMissingLanguagePackIsShownAtOnce() {
        let gap = TranslatorGap()
        XCTAssertTrue(gap.needsWarning(.needsDownload, packOnly: false, usesPacks: true))
        XCTAssertFalse(gap.needsWarning(.needsDownload, packOnly: true, usesPacks: true))
        XCTAssertFalse(gap.needsWarning(.ready, packOnly: false, usesPacks: false))
    }

    /// Ücretsiz motor bu Mac'te yokken satırlar paketten geliyorsa uyarı çıkmaz; art arda çevrilemeyen satırda çıkar.
    func testUnsupportedEngineWaitsForUntranslatedLinesWhilePacksWork() {
        var gap = TranslatorGap()
        XCTAssertFalse(gap.needsWarning(.unsupported, packOnly: false, usesPacks: true))
        for _ in 1..<TranslatorGap.limit { gap.lineFailed() }
        XCTAssertFalse(gap.needsWarning(.unsupported, packOnly: false, usesPacks: true))
        gap.lineFailed()
        XCTAssertTrue(gap.needsWarning(.unsupported, packOnly: false, usesPacks: true))
        XCTAssertFalse(gap.needsWarning(.unsupported, packOnly: true, usesPacks: true))
        // Paketten gelen satır uyarıyı kaldırır.
        gap.reset()
        XCTAssertFalse(gap.needsWarning(.unsupported, packOnly: false, usesPacks: true))
    }

    func testUnsupportedEngineWithoutPacksIsShownAtOnce() {
        XCTAssertTrue(TranslatorGap().needsWarning(.unsupported, packOnly: false, usesPacks: false))
    }

    // MARK: - Bağlantı Testi

    func testNothingIsTickedBeforeItIsTried() {
        XCTAssertEqual(ConnectionTest().marks, [.current, .todo, .todo])
    }

    func testOnlyPassedRowsAreTicked() {
        var test = ConnectionTest()
        test.picture = .running
        XCTAssertEqual(test.marks, [.current, .todo, .todo])
        test.picture = .failed("PS5 yanıt vermiyor.")
        test.translation = .passed
        XCTAssertEqual(test.marks, [.current, .done, .todo])
        test.picture = .passed
        test.subtitle = .failed("TV bağlı değil.")
        XCTAssertEqual(test.marks, [.done, .done, .current])
        test.subtitle = .passed
        XCTAssertEqual(test.marks, [.done, .done, .done])
    }

    // MARK: - TV listesi

    /// Elle yazılan TV arama bitince ve "Yeniden Ara"da kalır; aramada da bulunursa iki kez yazılmaz.
    func testTypedTVStaysAfterSearch() {
        let found = LGTV(name: "Salon", host: "192.168.1.20", brand: .lg)
        let typed = LGTV(name: "Samsung", host: "192.168.1.30", brand: .samsung)
        XCTAssertEqual(LGTV.merged(found: [], manual: [typed]), [typed])
        XCTAssertEqual(LGTV.merged(found: [found], manual: [typed]), [found, typed])
        let same = LGTV(name: "Elle", host: "192.168.1.20", brand: .lg)
        XCTAssertEqual(LGTV.merged(found: [found], manual: [same, typed]), [found, typed])
    }
}
