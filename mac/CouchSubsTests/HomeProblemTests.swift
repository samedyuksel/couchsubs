// SPDX-License-Identifier: AGPL-3.0-only

import CouchSubsCore
import RemotePlay
import XCTest
@testable import CouchSubs

/// Ana ekranın sorun kartı, Bağlantı Testi ve kurulumun görüntü kaynağı.
@MainActor
final class HomeProblemTests: XCTestCase {
    private let obs = WindowCaptureTarget(processName: "OBS", title: "Projector - Source: PS5")
    private let ps5 = RegisteredConsole(host: "192.168.1.253", name: "PS5-789", registKey: Data([1]), morning: Data([2]))

    private func ps5Model(_ services: FakeServices) -> AppModel {
        let store = MemoryStore()
        store.save(Data([1, 2, 3, 4, 5, 6, 7, 8]), for: StoreKey.accountId)
        store.save(ps5, for: StoreKey.console)
        let model = AppModel(services: services, store: store, defaults: .isolated())
        model.settings.output = .computer
        return model
    }

    private func windowModel(_ services: FakeServices) -> AppModel {
        let model = AppModel(services: services, store: MemoryStore(), defaults: .isolated())
        model.useCaptureWindow()
        model.settings.captureWindow = obs
        return model
    }

    // MARK: - Görüntü durdu

    func testMissingScreenRecordingPermissionIsItsOwnProblem() async {
        let model = windowModel(FakeServices())
        await model.start()
        model.sessionState = .disconnected(.other(RemotePlayWindowStream.permissionText))
        XCTAssertEqual(HomeProblem.current(model), .screenPermission)
        model.sessionState = .disconnected(.other("pencere siyah"))
        XCTAssertEqual(HomeProblem.current(model), .pictureStopped)
        // Pencereden okurken ağ önerisi yok.
        XCTAssertFalse(model.pictureStopNeedsNetworkAdvice)
        model.stop()
    }

    func testKnownReasonsDoNotGetNetworkAdvice() async {
        let model = ps5Model(FakeServices())
        await model.start()
        for reason in [DisconnectReason.loginPasscode, .loginPasscodeIncorrect, .registrationInvalid,
                       .rejected(DisconnectReason.remotePlayDisabled), .consoleClosedRepeatedly] {
            model.sessionState = .disconnected(reason)
            XCTAssertFalse(model.pictureStopNeedsNetworkAdvice, "\(reason)")
            XCTAssertEqual(HomeProblem.current(model), .pictureStopped)
        }
        for reason in [DisconnectReason.network, .unreachable, .notFound("192.168.1.253"), .noPicture] {
            model.sessionState = .disconnected(reason)
            XCTAssertTrue(model.pictureStopNeedsNetworkAdvice, "\(reason)")
        }
        model.stop()
    }

    // MARK: - Bağlantı Testi

    func testConnectionTestTicksOnlyWhatWasReached() async {
        let services = FakeServices()
        let model = ps5Model(services)
        XCTAssertEqual(model.connectionTest.marks, [.current, .todo, .todo])
        await model.runConnectionTest()
        XCTAssertEqual(model.connectionTest.picture, .passed)
        // Altyazı bu bilgisayarda gösteriliyor.
        XCTAssertEqual(model.connectionTest.subtitle, .passed)

        // Kayıtlı PS5 ağda yanıt vermiyor: tik yok.
        services.consoles = [ConsoleInfo(host: "192.168.1.20", name: "PS5-123", isAwake: true)]
        await model.runConnectionTest()
        guard case .failed = model.connectionTest.picture else { return XCTFail("\(model.connectionTest.picture)") }
        model.resetConnectionTest()
        XCTAssertEqual(model.connectionTest, ConnectionTest())
    }

    func testConnectionTestNeedsTheChosenWindow() async {
        let services = FakeServices()
        let model = windowModel(services)
        await model.runConnectionTest()
        XCTAssertEqual(model.connectionTest.picture,
                       .failed(String(format: String(localized: "Waiting for the selected window: %@"), obs.title)))
        services.openCaptureWindows = [obs]
        await model.runConnectionTest()
        XCTAssertEqual(model.connectionTest.picture, .passed)
        services.screenRecordingAllowedResult = false
        await model.runConnectionTest()
        XCTAssertEqual(model.connectionTest.picture, .failed(RemotePlayWindowStream.permissionText))
    }

    // MARK: - Kurulum ve paketler

    func testSetupGoesBackToTheConsolePicture() {
        let model = windowModel(FakeServices())
        model.settings.xboxFrameSource = .captureWindow
        model.resetSetup()
        XCTAssertEqual(model.settings.frameSource, .ps5)
        XCTAssertEqual(model.settings.xboxFrameSource, .xbox)

        model.settings.frameSource = .remotePlayWindow
        model.useConsolePicture()
        XCTAssertEqual(model.settings.frameSource, .ps5)
    }

    func testRenewingTheKeyDoesNotOpenTheTVWhileIdle() {
        let services = FakeServices()
        let store = MemoryStore()
        store.save(LGTV(name: "LG TV", host: "192.168.1.153"), for: StoreKey.tv)
        store.save("tv-key", for: StoreKey.tvKey)
        let model = AppModel(services: services, store: store, defaults: .isolated())
        model.settings.output = .tv
        let key = model.subtitleAccessKey
        model.rotateSubtitleKey()
        XCTAssertNotEqual(model.subtitleAccessKey, key)
        XCTAssertTrue(services.keepers.isEmpty)
    }

    func testClosedPacksAreRemembered() {
        let defaults = UserDefaults.isolated()
        let model = AppModel(services: FakeServices(), store: MemoryStore(), defaults: defaults)
        model.setPacks(["gta-6", "pool-gta-6"], on: false)
        XCTAssertEqual(model.disabledPacks, ["gta-6", "pool-gta-6"])
        XCTAssertEqual(defaults.stringArray(forKey: StoreKey.disabledPacks), ["gta-6", "pool-gta-6"])
        let reopened = AppModel(services: FakeServices(), store: MemoryStore(), defaults: defaults)
        XCTAssertEqual(reopened.disabledPacks, ["gta-6", "pool-gta-6"])
        reopened.setPacks(["gta-6", "pool-gta-6"], on: true)
        XCTAssertTrue(reopened.disabledPacks.isEmpty)
    }
}
