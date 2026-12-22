// SPDX-License-Identifier: AGPL-3.0-only
import XCTest
@testable import CouchSubsCore

/// "Telefonda oyna" (#1922): telefondaki kumandanın PS5 (libchiaki) ve Xbox biçimleri. Android GamepadInputTest ile aynı.
final class GamepadInputTests: XCTestCase {
    func testIdleMapsToNothing() {
        XCTAssertEqual(GamepadMapping.chiaki(.idle), ChiakiPad(buttons: 0, l2: 0, r2: 0, leftX: 0, leftY: 0, rightX: 0, rightY: 0))
        XCTAssertEqual(GamepadMapping.xboxButtons(.idle), 0)
    }

    func testFaceButtonsKeepTheirPlaceOnBothConsoles() {
        let state = GamepadState(buttons: [.south, .east, .west, .north])
        XCTAssertEqual(GamepadMapping.chiaki(state).buttons,
                       GamepadMapping.chiakiCross | GamepadMapping.chiakiMoon | GamepadMapping.chiakiBox | GamepadMapping.chiakiPyramid)
        XCTAssertEqual(GamepadMapping.xboxButtons(state),
                       GamepadMapping.xboxA | GamepadMapping.xboxB | GamepadMapping.xboxX | GamepadMapping.xboxY)
    }

    func testEveryButtonHasItsOwnChiakiBit() {
        let all: [GamepadButtons] = [.south, .east, .west, .north, .dpadUp, .dpadDown, .dpadLeft, .dpadRight, .leftShoulder,
                                     .rightShoulder, .leftStick, .rightStick, .menu, .view, .home, .touchpad]
        let bits = all.map { GamepadMapping.chiaki(GamepadState(buttons: $0)).buttons }
        XCTAssertEqual(Set(bits).count, all.count)
        XCTAssertTrue(bits.allSatisfy { $0 != 0 && $0.nonzeroBitCount == 1 })
        // libchiaki controller.h değerleri.
        XCTAssertEqual(GamepadMapping.chiaki(GamepadState(buttons: .dpadLeft)).buttons, 1 << 4)
        XCTAssertEqual(GamepadMapping.chiaki(GamepadState(buttons: .dpadUp)).buttons, 1 << 6)
        XCTAssertEqual(GamepadMapping.chiaki(GamepadState(buttons: .menu)).buttons, 1 << 12)
        XCTAssertEqual(GamepadMapping.chiaki(GamepadState(buttons: .home)).buttons, 1 << 15)
    }

    func testXboxButtonsFollowTheCloudPlayer() {
        XCTAssertEqual(GamepadMapping.xboxButtons(GamepadState(buttons: .home)), 2)
        XCTAssertEqual(GamepadMapping.xboxButtons(GamepadState(buttons: .menu)), 4)
        XCTAssertEqual(GamepadMapping.xboxButtons(GamepadState(buttons: .view)), 8)
        XCTAssertEqual(GamepadMapping.xboxButtons(GamepadState(buttons: .dpadRight)), 2048)
        XCTAssertEqual(GamepadMapping.xboxButtons(GamepadState(buttons: .rightStick)), 32768)
        // Dokunmatik yüzey Xbox'ta View.
        XCTAssertEqual(GamepadMapping.xboxButtons(GamepadState(buttons: .touchpad)), 8)
    }

    func testChiakiStickYIsInvertedAndClamped() {
        let pad = GamepadMapping.chiaki(GamepadState(leftX: 1, leftY: 1, rightX: -2, rightY: -0.5))
        XCTAssertEqual(pad.leftX, 32767)
        XCTAssertEqual(pad.leftY, -32767) // yukarı → libchiaki'de eksi
        XCTAssertEqual(pad.rightX, -32767)
        XCTAssertEqual(pad.rightY, 16384)
        XCTAssertEqual(GamepadMapping.axis(.nan), 0)
    }

    func testTriggers() {
        let pad = GamepadMapping.chiaki(GamepadState(leftTrigger: 1, rightTrigger: 0.5))
        XCTAssertEqual(pad.l2, 255)
        XCTAssertEqual(pad.r2, 128)
        XCTAssertEqual(GamepadMapping.xboxTrigger(1), 65535)
        XCTAssertEqual(GamepadMapping.xboxTrigger(-1), 0)
    }

    func testXboxPacketCarriesTheWholeState() {
        let state = GamepadState(buttons: [.south, .home], leftX: 0.5, leftY: 1, rightX: -1, rightY: 0, leftTrigger: 1, rightTrigger: 0)
        let packet = XboxChannels.gamepadPacket(sequence: 7, timestampMs: 12, state: state)
        XCTAssertEqual(packet.count, 38)
        func u16(_ at: Int) -> UInt16 { UInt16(packet[at]) | UInt16(packet[at + 1]) << 8 }
        func i16(_ at: Int) -> Int16 { Int16(bitPattern: u16(at)) }
        XCTAssertEqual(u16(0), 2)
        XCTAssertEqual(packet[14], 1) // kare sayısı
        XCTAssertEqual(packet[15], 0) // kumanda no
        XCTAssertEqual(u16(16), 16 | 2)
        XCTAssertEqual(i16(18), 16384)
        XCTAssertEqual(i16(20), 32767) // Xbox'ta Y yukarı artı
        XCTAssertEqual(i16(22), -32767)
        XCTAssertEqual(i16(24), 0)
        XCTAssertEqual(u16(26), 65535)
        XCTAssertEqual(u16(28), 0)
        // Eski boşta dokunuşu paketi aynı kalır.
        XCTAssertEqual(XboxChannels.gamepadPacket(sequence: 7, timestampMs: 12, state: GamepadState(leftX: Double(XboxChannels.idlePulseLeftThumbX) / 32767)),
                       XboxChannels.gamepadPacket(sequence: 7, timestampMs: 12, leftThumbX: XboxChannels.idlePulseLeftThumbX))
    }

    func testPlayNote() {
        XCTAssertEqual(PlayOnPhoneNote.of(streaming: false, controllerConnected: true), .waitingForPicture)
        XCTAssertEqual(PlayOnPhoneNote.of(streaming: true, controllerConnected: false), .connectController)
        XCTAssertEqual(PlayOnPhoneNote.of(streaming: true, controllerConnected: true), .none)
    }
}
