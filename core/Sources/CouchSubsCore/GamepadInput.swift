// SPDX-License-Identifier: AGPL-3.0-only
// "Telefonda oyna" (#1922): telefona Bluetooth ile bağlı kumandanın durumu ve konsola giden biçimleri.
// Telefon (iPhone GameController, Android InputDevice) kumandayı bu ortak duruma çevirir; PS5/PS4'e libchiaki'nin
// ChiakiControllerState alanları, Xbox'a `input` kanalının kumanda paketi olarak gider. Android'deki GamepadInput.kt ile
// aynı kurallar ve aynı testler.

/// Kumandanın düğmeleri (PlayStation ve Xbox yerleşimi aynı konumdadır: güney = Çarpı/A).
public struct GamepadButtons: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    /// Çarpı / A
    public static let south = GamepadButtons(rawValue: 1 << 0)
    /// Daire / B
    public static let east = GamepadButtons(rawValue: 1 << 1)
    /// Kare / X
    public static let west = GamepadButtons(rawValue: 1 << 2)
    /// Üçgen / Y
    public static let north = GamepadButtons(rawValue: 1 << 3)
    public static let dpadUp = GamepadButtons(rawValue: 1 << 4)
    public static let dpadDown = GamepadButtons(rawValue: 1 << 5)
    public static let dpadLeft = GamepadButtons(rawValue: 1 << 6)
    public static let dpadRight = GamepadButtons(rawValue: 1 << 7)
    /// L1 / LB
    public static let leftShoulder = GamepadButtons(rawValue: 1 << 8)
    /// R1 / RB
    public static let rightShoulder = GamepadButtons(rawValue: 1 << 9)
    /// L3 (sol çubuğa basış)
    public static let leftStick = GamepadButtons(rawValue: 1 << 10)
    /// R3 (sağ çubuğa basış)
    public static let rightStick = GamepadButtons(rawValue: 1 << 11)
    /// Options / Menu (Start)
    public static let menu = GamepadButtons(rawValue: 1 << 12)
    /// Create (Share) / View (Select)
    public static let view = GamepadButtons(rawValue: 1 << 13)
    /// PS / Xbox (Home) düğmesi
    public static let home = GamepadButtons(rawValue: 1 << 14)
    /// DualSense / DualShock dokunmatik yüzeye basış
    public static let touchpad = GamepadButtons(rawValue: 1 << 15)
}

/// Kumandanın anlık durumu. Çubuklar −1…1 (X sağa, Y YUKARI artı), tetikler 0…1.
public struct GamepadState: Equatable, Sendable {
    public var buttons: GamepadButtons
    public var leftX: Double
    public var leftY: Double
    public var rightX: Double
    public var rightY: Double
    public var leftTrigger: Double
    public var rightTrigger: Double

    public init(buttons: GamepadButtons = [], leftX: Double = 0, leftY: Double = 0, rightX: Double = 0, rightY: Double = 0,
                leftTrigger: Double = 0, rightTrigger: Double = 0) {
        self.buttons = buttons
        self.leftX = leftX
        self.leftY = leftY
        self.rightX = rightX
        self.rightY = rightY
        self.leftTrigger = leftTrigger
        self.rightTrigger = rightTrigger
    }

    /// Bırakılmış kumanda (bağlantı kesilince konsola bu gider: basılı kalan düğme olmasın).
    public static let idle = GamepadState()
}

/// libchiaki'nin `ChiakiControllerState` alanları (dokunmatik yüzey ve hareket sensörleri hariç).
public struct ChiakiPad: Equatable, Sendable {
    public var buttons: UInt32
    public var l2: UInt8
    public var r2: UInt8
    public var leftX: Int16
    /// libchiaki'de Y AŞAĞI artıdır (SDL ekseni).
    public var leftY: Int16
    public var rightX: Int16
    public var rightY: Int16
}

public enum GamepadMapping {
    // libchiaki controller.h: CHIAKI_CONTROLLER_BUTTON_*
    public static let chiakiCross: UInt32 = 1 << 0
    public static let chiakiMoon: UInt32 = 1 << 1
    public static let chiakiBox: UInt32 = 1 << 2
    public static let chiakiPyramid: UInt32 = 1 << 3
    public static let chiakiDpadLeft: UInt32 = 1 << 4
    public static let chiakiDpadRight: UInt32 = 1 << 5
    public static let chiakiDpadUp: UInt32 = 1 << 6
    public static let chiakiDpadDown: UInt32 = 1 << 7
    public static let chiakiL1: UInt32 = 1 << 8
    public static let chiakiR1: UInt32 = 1 << 9
    public static let chiakiL3: UInt32 = 1 << 10
    public static let chiakiR3: UInt32 = 1 << 11
    public static let chiakiOptions: UInt32 = 1 << 12
    public static let chiakiShare: UInt32 = 1 << 13
    public static let chiakiTouchpad: UInt32 = 1 << 14
    public static let chiakiPS: UInt32 = 1 << 15

    // Xbox `input` kanalı kumanda raporunun düğme bitleri (xbox-xcloud-player Input/Gamepad).
    public static let xboxNexus: UInt16 = 2
    public static let xboxMenu: UInt16 = 4
    public static let xboxView: UInt16 = 8
    public static let xboxA: UInt16 = 16
    public static let xboxB: UInt16 = 32
    public static let xboxX: UInt16 = 64
    public static let xboxY: UInt16 = 128
    public static let xboxDpadUp: UInt16 = 256
    public static let xboxDpadDown: UInt16 = 512
    public static let xboxDpadLeft: UInt16 = 1024
    public static let xboxDpadRight: UInt16 = 2048
    public static let xboxLeftShoulder: UInt16 = 4096
    public static let xboxRightShoulder: UInt16 = 8192
    public static let xboxLeftThumb: UInt16 = 16384
    public static let xboxRightThumb: UInt16 = 32768

    private static let chiakiTable: [(GamepadButtons, UInt32)] = [
        (.south, chiakiCross), (.east, chiakiMoon), (.west, chiakiBox), (.north, chiakiPyramid),
        (.dpadLeft, chiakiDpadLeft), (.dpadRight, chiakiDpadRight), (.dpadUp, chiakiDpadUp), (.dpadDown, chiakiDpadDown),
        (.leftShoulder, chiakiL1), (.rightShoulder, chiakiR1), (.leftStick, chiakiL3), (.rightStick, chiakiR3),
        (.menu, chiakiOptions), (.view, chiakiShare), (.touchpad, chiakiTouchpad), (.home, chiakiPS),
    ]

    private static let xboxTable: [(GamepadButtons, UInt16)] = [
        (.south, xboxA), (.east, xboxB), (.west, xboxX), (.north, xboxY),
        (.dpadUp, xboxDpadUp), (.dpadDown, xboxDpadDown), (.dpadLeft, xboxDpadLeft), (.dpadRight, xboxDpadRight),
        (.leftShoulder, xboxLeftShoulder), (.rightShoulder, xboxRightShoulder),
        (.leftStick, xboxLeftThumb), (.rightStick, xboxRightThumb),
        // Dokunmatik yüzey Xbox'ta yok: View'a (haritayı açan düğme çoğu oyunda) gider.
        (.menu, xboxMenu), (.view, xboxView), (.touchpad, xboxView), (.home, xboxNexus),
    ]

    /// −1…1 → −32767…32767 (sınır dışı değer kırpılır, NaN 0).
    public static func axis(_ value: Double) -> Int16 {
        guard value.isFinite else { return 0 }
        return Int16((min(1, max(-1, value)) * 32767).rounded())
    }

    /// 0…1 → 0…`top`.
    static func trigger<T: FixedWidthInteger>(_ value: Double, top: T) -> T {
        guard value.isFinite else { return 0 }
        return T((min(1, max(0, value)) * Double(top)).rounded())
    }

    /// PS5/PS4: libchiaki'nin kumanda durumu (Y ekseni ters çevrilir: libchiaki'de aşağı artı).
    public static func chiaki(_ state: GamepadState) -> ChiakiPad {
        var buttons: UInt32 = 0
        for (button, bit) in chiakiTable where state.buttons.contains(button) { buttons |= bit }
        return ChiakiPad(buttons: buttons,
                         l2: trigger(state.leftTrigger, top: UInt8.max), r2: trigger(state.rightTrigger, top: UInt8.max),
                         leftX: axis(state.leftX), leftY: axis(-state.leftY),
                         rightX: axis(state.rightX), rightY: axis(-state.rightY))
    }

    /// Xbox: kumanda raporunun düğme alanı.
    public static func xboxButtons(_ state: GamepadState) -> UInt16 {
        var buttons: UInt16 = 0
        for (button, bit) in xboxTable where state.buttons.contains(button) { buttons |= bit }
        return buttons
    }

    /// Xbox: tetik 0…65535.
    public static func xboxTrigger(_ value: Double) -> UInt16 { trigger(value, top: UInt16.max) }
}

/// "Telefonda oyna" ekranının notu (iPhone ve Android aynı kural).
public enum PlayOnPhoneNote: Equatable, Sendable {
    /// Kumanda bağlı değil: "Kumandanızı telefona Bluetooth ile bağlayın".
    case connectController
    /// Konsol bağlı değil (bağlanıyor ya da koptu): görüntü bekleniyor.
    case waitingForPicture
    /// Her şey hazır: not yok.
    case none

    public static func of(streaming: Bool, controllerConnected: Bool) -> PlayOnPhoneNote {
        if !streaming { return .waitingForPicture }
        return controllerConnected ? .none : .connectController
    }
}
