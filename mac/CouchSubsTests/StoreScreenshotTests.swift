// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import CouchSubsCore
import RemotePlay
import SwiftUI
import XCTest
@testable import CouchSubs
@testable import CouchSubsCore

/// README ve Mac App Store görüntüleri: uygulamanın kendi ekranları, koyu temada, örnek verilerle (sahte hizmetler,
/// bellekteki kayıt). Yalnız `COUCHSUBS_STORE_SHOTS` (klasör) verilince çalışır; `scripts/mac-screenshots.sh` başlatır.
/// Dil test sürecinin dilidir (`xcodebuild -testLanguage tr|en`), dosya adının sonuna yazılır: `01-ana-tr.png`.
///
/// Klasörde README için pencere görüntüleri (1200 × 760 nokta, 2x), `appstore/` altında tam 2880 × 1800 piksel, saydamlığı
/// olmayan görüntüler (düz zemin üstünde aynı pencere). Çeviri sürdüğü için reklam bandı uygulamanın kendi kuralıyla
/// gizlidir. Görüntülerde gerçek oyun karesi, kişisel veri ve hata yoktur; sahne uygulamanın kendi çizimi, cümleler özgündür.
@MainActor
final class StoreScreenshotTests: XCTestCase {
    private static let scale: CGFloat = 2
    private static let store = CGSize(width: 2880, height: 1800)
    private var windows: [NSWindow] = []
    private static var plain = false

    func testCaptureStoreScreens() async throws {
        guard let path = ProcessInfo.processInfo.environment["COUCHSUBS_STORE_SHOTS"] else {
            throw XCTSkip("COUCHSUBS_STORE_SHOTS verilmedi")
        }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("appstore"), withIntermediateDirectories: true)
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let introPlayed = UserDefaults.standard.bool(forKey: "introPlayed")
        UserDefaults.standard.set(true, forKey: "introPlayed")
        defer { UserDefaults.standard.set(introPlayed, forKey: "introPlayed") }
        NSApp.activate(ignoringOtherApps: true)

        let size = CGSize(width: DS.size("windowWidth"), height: DS.size("windowHeight"))
        let model = try await sampleModel()
        // Kare hızı gerçek sayaçtan hesaplanır: örnek kareler çekim boyunca saniyede on kez sayılır.
        let frames = Task { while !Task.isCancelled { model.countSampleFrame(); try? await Task.sleep(for: .milliseconds(100)) } }
        defer { frames.cancel() }

        func save(_ name: String, _ image: CGImage, store: CGImage? = nil) throws {
            try write(image, to: folder.appendingPathComponent("\(name)-\(language).png"))
            try write(store ?? onBackdrop(image), to: folder.appendingPathComponent("appstore/\(name)-\(language).png"))
        }

        let screens: [(String, () -> Void)] = [
            ("01-ana", { model.showSettings = false; model.showHistory = false }),
            ("03-oyun-paketleri", { model.openSettings(.translation, page: .packs) }),
            // Ayarlar kurulum sonrası hâliyle (ücretsiz çeviri, anahtar ekleme düğmeleri).
            ("04-ayarlar", { model.settings.translationEngine = .free; model.removeKey(.gemini); model.openSettings(.translation) }),
            ("05-ayarlar-altyazi", { model.openSettings(.subtitles) }),
        ]
        for (name, prepare) in screens {
            prepare()
            let window = show(AnyView(RootView().environmentObject(model)), size: size)
            // Ana ekranın sayaçları (kare hızı, ortalama gecikme) birkaç saniyede oturur.
            try await Task.sleep(for: .seconds(4))
            try save(name, capture(window))
            try diagnose(window, name: name, folder: folder)
            window.close()
            if language == "tr", name == "01-ana" || name == "04-ayarlar" {
                Self.plain = true
                let window = show(AnyView(RootView().environmentObject(model)), size: size)
                Self.plain = false
                try await Task.sleep(for: .seconds(4))
                try write(capture(window), to: folder.appendingPathComponent("tani/\(name)-sade.png"))
                window.close()
            }
        }

        // Bilgisayar ekranındaki altyazı penceresi; altında uygulamanın kendi çizdiği sahne.
        func overlay(_ size: CGSize) async throws -> CGImage {
            let geometry = OverlayGeometry()
            geometry.scale = size.height / 1080
            geometry.screen = size
            let view = ZStack(alignment: .bottom) {
                DSPerdeScene()
                SubtitleOverlayView(geometry: geometry, actions: OverlayActions(move: {}, resize: { _ in }, resizeHeight: { _ in }, endMove: {}))
                    .frame(width: size.width * 0.8, height: size.height * 0.4)
                    .padding(.bottom, size.height * 0.07)
            }
            let window = show(AnyView(view.environmentObject(model)), size: size, titled: false)
            try await Task.sleep(for: .seconds(1.5))
            defer { window.close() }
            return try capture(window)
        }
        let full = CGSize(width: Self.store.width / Self.scale, height: Self.store.height / Self.scale)
        try await save("02-altyazi-penceresi", overlay(size), store: opaque(overlay(full)))

        // Kurulum: konsol eşleştirme ve altyazının gideceği TV.
        let services = FakeServices()
        services.consoles = [ConsoleInfo(host: "192.168.1.20", name: "PS5-101", isAwake: true)]
        let setup = AppModel(services: services, store: MemoryStore(), defaults: .isolated())
        setup.accountId = Data(repeating: 1, count: 8)
        setup.settings.settingsLayoutNoticeSeen = true
        TVSetupStep.preview = .init(tvs: Self.tvs)
        defer { TVSetupStep.preview = nil }
        for (name, step) in [("06-kurulum-konsol", AppModel.Step.console), ("07-kurulum-tv", .tv)] {
            setup.step = step
            let window = show(AnyView(WizardView().environmentObject(setup)), size: size)
            try await Task.sleep(for: .seconds(3))
            try save(name, capture(window))
            try diagnose(window, name: name, folder: folder)
            window.close()
        }
        windows.forEach { $0.close() }
    }

    // MARK: Örnek veri

    private static var tvs: [LGTV] {
        let turkish = Bundle.main.preferredLocalizations.first == "tr"
        return [LGTV(name: turkish ? "Salon TV" : "Living Room TV", host: "192.168.1.30"),
                LGTV(name: turkish ? "Yatak Odası TV" : "Bedroom TV", host: "192.168.1.31")]
    }

    /// Özgün (hiçbir oyundan alınmamış) örnek konuşma; en yenisi sonda.
    private static let lines = [
        ("Eren: Snow by midnight. We should move.", "Eren: Gece yarısına kar var. Yola çıkalım."),
        ("Maya: Give me a minute, the map is soaked.", "Maya: Bir dakika ver, harita sırılsıklam."),
        ("Eren: I marked the ferry on the back.", "Eren: Feribotu arkasına işaretledim."),
        ("Maya: You think of everything, don't you?", "Maya: Sen de her şeyi düşünüyorsun, değil mi?"),
        ("Eren: Not everything. I forgot the matches.", "Eren: Her şeyi değil. Kibritleri unuttum."),
        ("Maya: The lighthouse went dark an hour ago.", "Maya: Deniz feneri bir saat önce söndü."),
        ("Eren: Then we take the old coast road.", "Eren: O zaman eski sahil yolundan gideriz."),
        ("Maya: Keep your lantern low. Someone's out there.", "Maya: Fenerini kısık tut. Dışarıda biri var."),
    ]

    /// Kurulumu bitmiş, çeviri süren uygulama: konsol ve TV bağlı, oyun tanınmış, Canlı Akış dolu, uygulama güncel.
    private func sampleModel() async throws -> AppModel {
        let store = MemoryStore()
        store.save(Data(repeating: 1, count: 8), for: StoreKey.accountId)
        store.save(RegisteredConsole(host: "192.168.1.20", name: "PS5-101", registKey: Data(repeating: 0x31, count: 16),
                                     morning: Data(repeating: 2, count: 16)), for: StoreKey.console)
        store.save(Self.tvs[0], for: StoreKey.tv)
        store.save("tv-key", for: StoreKey.tvKey)
        store.save("sample", for: StoreKey.geminiKey)
        let model = AppModel(services: FakeServices(), store: store, defaults: .isolated())
        // Paketler açılışta arka planda okunur; bitince yerine örnek liste konur (paketler depoda değil).
        try await Task.sleep(for: .seconds(2))
        model.installedPacks = [("alan-wake-2", "Alan Wake 2", 4_120), ("red-dead-redemption-2", "Red Dead Redemption 2", 38_400),
                                ("hogwarts-legacy", "Hogwarts Legacy", 8_553), ("ac-valhalla", "Assassin's Creed Valhalla", 25_857)]
            .map { GamePackLibrary.Info(id: $0.0, title: $0.1, entries: $0.2, builtIn: true) }
        model.settings.translationEngine = .gemini
        model.settings.settingsLayoutNoticeSeen = true
        model.settings.usageNoticeSeen = true
        AppVersionStatus.shared.state = .upToDate
        model.isRunning = true
        model.sessionState = .streaming
        model.tvClients = 1
        model.gameChoice.choose("Alan Wake 2")
        let now = Date()
        for (index, line) in Self.lines.enumerated() {
            let age = Double(Self.lines.count - 1 - index)
            model.history.add(source: line.0, translation: line.1, origin: index == 3 ? .engine : .pack, date: now.addingTimeInterval(-9 * age - 2))
        }
        model.lastSource = Self.lines.last!.0
        model.lastTranslation = Self.lines.last!.1
        model.lastMetrics = LineMetrics(ocrMs: 41, translationMs: nil, totalMs: 146, confidence: 97, origin: .pack)
        model.overlayLines = [SubtitleStack.Line(id: 1, text: Self.lines.last!.1, role: .current, paragraphs: false, fading: false)]
        return model
    }

    // MARK: Pencere ve çizim

    /// Ekran 1x olsa da (CI koşucusu) 2x çizen, her zaman öndeymiş gibi görünen pencere; sistem ekrana sığdırmaz.
    private final class ShotWindow: NSWindow {
        override var backingScaleFactor: CGFloat { StoreScreenshotTests.scale }
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
        override var canBecomeKey: Bool { true }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    private func show(_ view: AnyView, size: CGSize, titled: Bool = true) -> NSWindow {
        let style: NSWindow.StyleMask = titled ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : [.borderless]
        let window = (Self.plain ? NSWindow.self : ShotWindow.self).init(contentRect: NSRect(origin: NSPoint(x: 40, y: 40), size: size), styleMask: style, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(Color.dsBackground)
        window.contentView = NSHostingView(rootView: view.appSurface().environment(\.colorScheme, .dark).environment(\.displayScale, Self.scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity))
        window.setFrame(NSRect(origin: NSPoint(x: 40, y: 40), size: size), display: true)
        window.makeKeyAndOrderFront(nil)
        windows.append(window)
        return window
    }

    /// Pencereyi çerçevesiyle (trafik ışıkları dahil) 2x çizer.
    private func capture(_ window: NSWindow) throws -> CGImage {
        let view = try XCTUnwrap(window.contentView?.superview ?? window.contentView)
        let bounds = view.bounds
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * Self.scale), pixelsHigh: Int(bounds.height * Self.scale),
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = bounds.size
        view.cacheDisplay(in: bounds, to: rep)
        return try XCTUnwrap((rep.retagging(with: .sRGB) ?? rep).cgImage)
    }

    // GEÇİCİ tanı: koşucuda kaydırılan içerik neden boş çıkıyor.
    private func diagnose(_ window: NSWindow, name: String, folder: URL) throws {
        guard Bundle.main.preferredLocalizations.first == "tr" else { return }
        let out = folder.appendingPathComponent("tani")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let view = try XCTUnwrap(window.contentView?.superview)
        func rep() throws -> NSBitmapImageRep {
            let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2),
                                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            rep.size = view.bounds.size
            return rep
        }
        let layer = try rep()
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: layer))
        view.layer?.render(in: context.cgContext)
        context.flushGraphics()
        try write(XCTUnwrap(layer.cgImage), to: out.appendingPathComponent("\(name)-layer.png"))
        typealias Snap = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
           let image = unsafeBitCast(symbol, to: Snap.self)(.null, 8, UInt32(window.windowNumber), 1 << 3)?.takeRetainedValue() {
            try write(image, to: out.appendingPathComponent("\(name)-sunucu.png"))
        }
        var text = "ekran \(NSScreen.main?.backingScaleFactor ?? 0) \(NSScreen.main?.frame ?? .zero) görünür \(window.occlusionState.contains(.visible))\n"
        func walk(_ view: NSView, _ depth: Int) {
            let layer = view.layer
            text += String(repeating: " ", count: depth) + "\(type(of: view)) \(view.frame) gizli:\(view.isHidden) alfa:\(view.alphaValue) katman:\(layer.map { "\(type(of: $0)) o\($0.opacity) s\($0.contentsScale) f\($0.filters?.count ?? 0) c\($0.contents != nil) m\($0.mask != nil)" } ?? "-")\n"
            if depth < 24 { view.subviews.forEach { walk($0, depth + 1) } }
        }
        walk(view, 0)
        try text.write(to: out.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
        if let scroll = first(NSScrollView.self, in: view), let document = scroll.documentView {
            let rep = try XCTUnwrap(document.bitmapImageRepForCachingDisplay(in: document.bounds))
            document.cacheDisplay(in: document.bounds, to: rep)
            try write(XCTUnwrap(rep.cgImage), to: out.appendingPathComponent("\(name)-belge.png"))
        }
    }

    private func first<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for child in view.subviews.reversed() { if let match = first(type, in: child) { return match } }
        return nil
    }

    private func context(_ size: CGSize) throws -> CGContext {
        // Mağaza saydam görüntü kabul etmez: saydamlık kanalı yok.
        try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    }

    private func opaque(_ image: CGImage) throws -> CGImage {
        let context = try context(Self.store)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(origin: .zero, size: Self.store))
        return try XCTUnwrap(context.makeImage())
    }

    /// Düz koyu marka zemini üstünde pencere: köşeleri yuvarlak, altında yumuşak gölge.
    private func onBackdrop(_ image: CGImage) throws -> CGImage {
        let context = try context(Self.store)
        context.setFillColor(CGColor(srgbRed: 0.165, green: 0.137, blue: 0.106, alpha: 1))
        context.fill(CGRect(origin: .zero, size: Self.store))
        let size = CGSize(width: image.width, height: image.height)
        let frame = CGRect(x: ((Self.store.width - size.width) / 2).rounded(), y: ((Self.store.height - size.height) / 2).rounded(),
                           width: size.width, height: size.height)
        let shape = CGPath(roundedRect: frame, cornerWidth: 12 * Self.scale, cornerHeight: 12 * Self.scale, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -24), blur: 80, color: CGColor(gray: 0, alpha: 0.6))
        context.addPath(shape)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fillPath()
        context.restoreGState()
        context.addPath(shape)
        context.clip()
        context.draw(image, in: frame)
        return try XCTUnwrap(context.makeImage())
    }

    private func write(_ image: CGImage, to file: URL) throws {
        let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: file)
    }
}
