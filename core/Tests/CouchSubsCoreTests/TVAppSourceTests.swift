// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

/// Android TV uygulamasının kaynağı ve güncelleme önerisi (#1809). Ortak deneme dosyası Fixtures/tv-app-source.json (Windows
/// `TvAppSourceTests`, Android `TvAppSourceTest` aynı dosyayı okur).
final class TVAppSourceTests: XCTestCase {
    private struct Fixture: Decodable {
        struct Source: Decodable {
            let name, version, source: String
            let evidence, knownPlay: Bool?
            let knownVersion: String?
        }
        struct Decision: Decodable {
            let name, version, bundled, source, log: String
            let suggests: Bool
        }
        struct Latest: Decodable {
            let name, version, bundled, latest: String
            let platform, knownVersion: String?
            let reportsPlay: Bool
            let knownPlay: Bool?
        }
        struct User: Decodable {
            let output: String
            let user: String?
        }
        let minPlayVersion: String
        let unmarkedPlayVersions: [String]
        let sources: [Source]
        let decisions: [Decision]
        let latest: [Latest]
        let users: [User]
    }

    private func fixture() throws -> Fixture {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("tv-app-source.json")
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }

    func testFixtureCases() throws {
        let fixture = try fixture()
        XCTAssertEqual(fixture.minPlayVersion, TVAppSource.minPlayVersion)
        XCTAssertEqual(Set(fixture.unmarkedPlayVersions), TVAppSource.unmarkedPlayVersions)
        XCTAssertFalse(fixture.sources.isEmpty || fixture.decisions.isEmpty || fixture.latest.isEmpty || fixture.users.isEmpty)
        for item in fixture.sources {
            let known = TVAppSource.Known(fromPlay: item.knownPlay, version: item.knownVersion)
            XCTAssertEqual(TVAppSource.of(version: item.version, evidence: item.evidence, known: known).rawValue, item.source, item.name)
        }
        for item in fixture.decisions {
            let source = try XCTUnwrap(TVAppSource(rawValue: item.source))
            XCTAssertEqual(source.suggestsUpdate(version: item.version, bundled: item.bundled), item.suggests, item.name)
            XCTAssertEqual(source.logLine(version: item.version, bundled: item.bundled), item.log, item.name)
        }
        for item in fixture.latest {
            let known = TVAppSource.Known(fromPlay: item.knownPlay, version: item.knownVersion)
            XCTAssertEqual(TVAppSource.latest(for: item.platform.flatMap(TVAppPlatform.init(rawValue:)), version: item.version,
                                              reportsPlay: item.reportsPlay, bundled: item.bundled, known: known), item.latest, item.name)
        }
        for item in fixture.users {
            XCTAssertEqual(AndroidTVProfile.number(from: item.output), item.user, item.output)
        }
    }

    /// Mac'in kaydı (Windows `TvAppRecord` ile aynı): kaynağı yazılmadan önceki kayıt bu Mac'in kurduğudur.
    func testRecordKeepsTheSourceOfTheCopy() {
        let store = EphemeralStore()
        let record = TVAppRecord(store: store)
        XCTAssertNil(record.known)
        XCTAssertTrue(record.needsInstall("0.9.149"))
        // Kaynağı bilinmeyen mağaza sürümü kayda yazılmaz.
        XCTAssertEqual(record.report("0.9.140", fromPlay: false, bundled: "0.9.149"), .unknown)
        XCTAssertNil(record.known)
        // Denetim paketten eski sürümü döndürdü: dokunulmayan mağaza kopyası.
        record.saveInstalled("0.9.140", bundled: "0.9.149")
        XCTAssertEqual(record.known, .init(fromPlay: true, version: "0.9.140"))
        XCTAssertFalse(record.needsInstall("0.9.149"))
        XCTAssertEqual(record.report("0.9.140", fromPlay: false, bundled: "0.9.149"), .play)
        // Yerine hata ayıklamayla kurulan kopya geçti.
        XCTAssertEqual(record.report("0.9.144", fromPlay: false, bundled: "0.9.149"), .adb)
        XCTAssertEqual(record.known, .init(fromPlay: false, version: "0.9.144"))
        XCTAssertTrue(record.needsInstall("0.9.149"))
        // Kaldırılıp mağazadan kuruldu: bilinen sürüm daha yeniydi.
        XCTAssertEqual(record.report("0.9.140", fromPlay: false, bundled: "0.9.149"), .play)
        // Sürüm bildirmeyen çok eski uygulama mağazadan gelmiş olamaz.
        XCTAssertEqual(record.report("", fromPlay: false, bundled: "0.9.149"), .adb)
        XCTAssertNil(record.known)
        store.save("0.9.140", for: StoreKey.tvAppVersion)
        store.remove(StoreKey.tvAppFromPlay)
        XCTAssertEqual(record.report("0.9.140", fromPlay: false, bundled: "0.9.149"), .adb)
    }

    func testProfileOptionAndFallback() {
        XCTAssertEqual(AndroidTVProfile.option("10"), "--user 10 ")
        XCTAssertEqual(AndroidTVProfile.option(nil), "")
        XCTAssertFalse(AndroidTVProfile.refused("Success\n"))
        XCTAssertFalse(AndroidTVProfile.refused("Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE: signatures do not match]"))
        XCTAssertTrue(AndroidTVProfile.refused("Failure [INSTALL_FAILED_USER_RESTRICTED: Install canceled by user]"))
        XCTAssertTrue(AndroidTVProfile.refused("Error: Unknown option --user"))
    }
}
