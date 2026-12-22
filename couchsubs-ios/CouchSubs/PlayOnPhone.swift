// SPDX-License-Identifier: AGPL-3.0-only
// "Telefonda oyna" (#1922): altyazı ekranında oyunun görüntüsü (PS5/PS4/Xbox), sesi ve telefona Bluetooth ile bağlı
// kumanda. Görüntü çözücünün verdiği karedir (`CVPixelBuffer`, ek çözme ya da kopya yok) ve AVSampleBufferDisplayLayer ile
// çizilir; okuma ve çeviri hattı aynı kalır. Kumanda GameController ile okunur, ortak `GamepadState`'e çevrilip konsola
// gider (PS5: libchiaki, Xbox: input kanalı). Android'de aynı iş PhoneSubtitleActivity + GamepadReader + play-output.c.

import AVFoundation
import Combine
import CoreMedia
import CouchSubsCore
import GameController
import SwiftUI
import UIKit

/// Oyunun görüntüsünü çizen katman. Kareler çözme kuyruğundan gelir; katman her iş parçacığından kare alabilir.
final class PlayVideo: @unchecked Sendable {
    let layer = AVSampleBufferDisplayLayer()
    private let lock = NSLock()
    private var format: CMVideoFormatDescription?
    private var formatSize = CGSize.zero

    init() {
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = UIColor.black.cgColor
    }

    /// Çözülen kare; hemen gösterilir (zaman damgası yok, gecikme eklenmez).
    func show(_ buffer: CVPixelBuffer) {
        let sample: CMSampleBuffer? = lock.withLock {
            let size = CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
            if format == nil || size != formatSize || !CMVideoFormatDescriptionMatchesImageBuffer(format!, imageBuffer: buffer) {
                format = nil
                var description: CMVideoFormatDescription?
                CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &description)
                format = description
                formatSize = size
            }
            guard let format else { return nil }
            var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                            decodeTimeStamp: .invalid)
            var sample: CMSampleBuffer?
            CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: format,
                                                     sampleTiming: &timing, sampleBufferOut: &sample)
            return sample
        }
        guard let sample else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary],
           let first = attachments.first {
            first[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        if #available(iOS 17.0, *) {
            let renderer = layer.sampleBufferRenderer
            if renderer.status == .failed { renderer.flush() }
            renderer.enqueue(sample)
        } else {
            if layer.status == .failed { layer.flush() }
            layer.enqueue(sample)
        }
    }

    func clear() {
        if #available(iOS 17.0, *) {
            layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        } else {
            layer.flushAndRemoveImage()
        }
    }
}

/// `PlayVideo` katmanını taşıyan görünüm.
struct PlayVideoView: UIViewRepresentable {
    let video: PlayVideo

    final class Host: UIView {
        var video: PlayVideo? {
            didSet {
                oldValue?.layer.removeFromSuperlayer()
                if let video { layer.addSublayer(video.layer) }
                setNeedsLayout()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            video?.layer.frame = bounds
            CATransaction.commit()
        }
    }

    func makeUIView(context: Context) -> Host {
        let view = Host()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        view.video = video
        return view
    }

    func updateUIView(_ uiView: Host, context: Context) {
        if uiView.video !== video { uiView.video = video }
    }
}

/// Telefona bağlı kumanda (GameController). Bağlıysa her değişiklikte `onChange`'e ortak durum verilir.
@MainActor
final class GamepadLink: ObservableObject {
    /// Telefona bağlı, oynamaya uygun (genişletilmiş) bir kumanda var.
    @Published private(set) var connected = false
    /// Kumandanın durumu değişti (ana iş parçacığında).
    var onChange: (GamepadState) -> Void = { _ in }
    private var observers: [NSObjectProtocol] = []
    private var last = GamepadState.idle
    private var active = false

    /// Ölü bölge: çubuğun ortadaki titreşimi konsola gitmesin.
    nonisolated static let deadZone = 0.08

    nonisolated static func stick(_ value: Float) -> Double {
        let v = Double(value)
        return v.isNaN || abs(v) < deadZone ? 0 : min(1, max(-1, v))
    }

    func start() {
        guard !active else { return }
        active = true
        let center = NotificationCenter.default
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        GCController.startWirelessControllerDiscovery {}
        refresh()
    }

    func stop() {
        guard active else { return }
        active = false
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        GCController.stopWirelessControllerDiscovery()
        for controller in GCController.controllers() { controller.extendedGamepad?.valueChangedHandler = nil }
        release()
    }

    /// Bırakılmış durum gönderilir (basılı kalan düğme olmasın).
    func release() {
        guard last != .idle else { return }
        last = .idle
        onChange(.idle)
    }

    private func refresh() {
        let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
        connected = !pads.isEmpty
        for controller in pads {
            guard let gamepad = controller.extendedGamepad else { continue }
            // PS/Xbox (Home) ve Options/Menu düğmeleri iOS'un kendi işine (Game Center, ekran kaydı) gitmesin.
            for button in [gamepad.buttonHome, gamepad.buttonOptions, gamepad.buttonMenu] as [GCControllerButtonInput?] {
                button?.preferredSystemGestureState = .disabled
            }
            gamepad.valueChangedHandler = { [weak self] pad, _ in
                let state = Self.state(of: pad)
                MainActor.assumeIsolated {
                    guard let self, self.active, state != self.last else { return }
                    self.last = state
                    self.onChange(state)
                }
            }
        }
        if pads.isEmpty { release() }
    }

    /// GameController durumu → ortak durum (GameController'da da Y yukarı artı).
    nonisolated static func state(of pad: GCExtendedGamepad) -> GamepadState {
        var buttons: GamepadButtons = []
        func add(_ input: GCControllerButtonInput?, _ button: GamepadButtons) { if input?.isPressed == true { buttons.insert(button) } }
        add(pad.buttonA, .south)
        add(pad.buttonB, .east)
        add(pad.buttonX, .west)
        add(pad.buttonY, .north)
        add(pad.dpad.up, .dpadUp)
        add(pad.dpad.down, .dpadDown)
        add(pad.dpad.left, .dpadLeft)
        add(pad.dpad.right, .dpadRight)
        add(pad.leftShoulder, .leftShoulder)
        add(pad.rightShoulder, .rightShoulder)
        add(pad.leftThumbstickButton, .leftStick)
        add(pad.rightThumbstickButton, .rightStick)
        add(pad.buttonMenu, .menu)
        add(pad.buttonOptions, .view)
        add(pad.buttonHome, .home)
        if let dualSense = pad as? GCDualSenseGamepad { add(dualSense.touchpadButton, .touchpad) }
        if let dualShock = pad as? GCDualShockGamepad { add(dualShock.touchpadButton, .touchpad) }
        return GamepadState(buttons: buttons,
                            leftX: stick(pad.leftThumbstick.xAxis.value), leftY: stick(pad.leftThumbstick.yAxis.value),
                            rightX: stick(pad.rightThumbstick.xAxis.value), rightY: stick(pad.rightThumbstick.yAxis.value),
                            leftTrigger: Double(pad.leftTrigger.value), rightTrigger: Double(pad.rightTrigger.value))
    }
}
