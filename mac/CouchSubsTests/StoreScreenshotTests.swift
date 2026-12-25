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
/// gizlidir. Görüntülerde gerçek oyun karesi, kişisel veri ve hata yoktur; sahne ve paket kapakları
/// uygulamanın kendi çizimi, cümleler özgün; oyun adları ve paketlerin satır sayıları gerçektir.
@MainActor
final class StoreScreenshotTests: XCTestCase {
    private static let scale: CGFloat = 2
    private static let store = CGSize(width: 2880, height: 1800)
    private var windows: [NSWindow] = []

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
            try write(store == nil ? roundedCorners(image) : image, to: folder.appendingPathComponent("\(name)-\(language).png"))
            try write(store ?? onBackdrop(image), to: folder.appendingPathComponent("appstore/\(name)-\(language).png"))
        }

        // Altyazı ayarlarının önizlemesi de aynı özgün satırlarla (Android ve Windows vitriniyle aynı).
        let samples = SubtitleSample.lines
        defer { SubtitleSample.lines = samples }
        SubtitleSample.lines = [("Jason", DemoScript.lines[5].turkish.components(separatedBy: " Burada")[0]), ("Lucia", DemoScript.lines[2].turkish),
                                ("Jason", DemoScript.lines[6].turkish)]

        let screens: [(String, () -> Void)] = [
            ("01-ana", { model.showSettings = false; model.showHistory = false }),
            ("03-oyun-paketleri", {
                // Oynanan paketin arkasındaki ışıma bulanıklık ister; `cacheDisplay` onu keskin leke gibi çizer.
                model.gameChoice.clear()
                // Testte paket sunucusu kurulmaz ve "Paketleri Şimdi Güncelle" kapalı kalır; örneği hiç istek göndermez.
                let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("couchsubs-vitrin-\(UUID().uuidString)")
                model.packUpdater = PackUpdater(baseURL: URL(string: "https://packs.invalid")!, directory: temporary,
                                                stateFile: temporary.appendingPathComponent("packs-remote.json"),
                                                fetch: { _ in throw URLError(.cancelled) })
                model.openSettings(.translation, page: .packs)
            }),
            ("04-ayarlar", { model.openSettings(.translation) }),
            ("05-ayarlar-altyazi", { model.openSettings(.subtitles) }),
        ]
        for (name, prepare) in screens {
            prepare()
            let window = show(AnyView(RootView().environmentObject(model)), size: size)
            // Ana ekranın sayaçları (kare hızı, ortalama gecikme) birkaç saniyede oturur. Koşucuda Apple çeviri dili kurulu
            // olmadığından uygulama "Sorun Var" der; örnek durumda motor hazırdır.
            try await Task.sleep(for: .seconds(4))
            model.translatorStatus = .ready
            try await Task.sleep(for: .seconds(1))
            try save(name, capture(window))
            window.close()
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
        services.consoles = [ConsoleInfo(host: "192.168.1.103", name: "PS5-002", isAwake: true)]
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
            window.close()
        }
        windows.forEach { $0.close() }
    }

    // MARK: Örnek veri

    private static var tvs: [LGTV] {
        let turkish = Bundle.main.preferredLocalizations.first == "tr"
        return [LGTV(name: turkish ? "Salon TV" : "Living Room TV", host: "192.168.1.50"),
                LGTV(name: turkish ? "Yatak Odası TV" : "Bedroom TV", host: "192.168.1.51")]
    }

    /// Oynanan oyun, konuşanlar ve satırlar dört platformun vitrininde aynı: deneme modunun özgün satırları, en yenisi sonda.
    private static let game = "Grand Theft Auto VI"
    private static let lines = [9, 4, 6, 0, 1, 2].enumerated().map { index, line in
        let speaker = index % 2 == 0 ? "Jason" : "Lucia"
        return ("\(speaker): \(DemoScript.lines[line].english)", "\(speaker): \(DemoScript.lines[line].turkish)")
    }

    private static func pack(_ id: String, _ title: String, _ entries: Int) -> GamePackLibrary.Info {
        .init(id: id, title: title, entries: entries, builtIn: true)
    }

    /// Kurulu paketler: yayındaki gerçek adlar ve satır sayıları, dört platformda aynı sırayla (paketlerin kendisi depoda yok).
    private static let packs = [
        pack("gta-6", game, 683_718), pack("red-dead-redemption-2", "Red Dead Redemption 2", 195_421),
        pack("gta-v", "Grand Theft Auto V", 190_566),
        pack("call-of-duty-modern-warfare-2019", "Call of Duty: Modern Warfare (2019)", 51_130),
        pack("assassins-creed-shadows", "Assassin's Creed Shadows", 39_615),
        pack("elden-ring", "Elden Ring + Shadow of the Erdtree", 37_951),
        pack("mafia-the-old-country", "Mafia: The Old Country", 18_064), pack("hogwarts-legacy", "Hogwarts Legacy", 8_621),
    ]

    /// Kurulumu bitmiş, çeviri süren uygulama: konsol ve TV bağlı, oyun tanınmış, Canlı Akış dolu, uygulama güncel.
    private func sampleModel() async throws -> AppModel {
        let store = MemoryStore()
        store.save(Data(repeating: 1, count: 8), for: StoreKey.accountId)
        store.save(RegisteredConsole(host: "192.168.1.103", name: "PS5-002", registKey: Data(repeating: 0x31, count: 16),
                                     morning: Data(repeating: 2, count: 16)), for: StoreKey.console)
        store.save(Self.tvs[0], for: StoreKey.tv)
        store.save("tv-key", for: StoreKey.tvKey)
        let model = AppModel(services: FakeServices(), store: store, defaults: .isolated())
        // Paketler açılışta arka planda okunur; bitince yerine örnek liste konur (paketler depoda değil).
        try await Task.sleep(for: .seconds(2))
        model.installedPacks = Self.packs
        model.settings.translationEngine = .free
        model.settings.settingsLayoutNoticeSeen = true
        model.settings.usageNoticeSeen = true
        AppVersionStatus.shared.state = .upToDate
        model.isRunning = true
        model.sessionState = .streaming
        model.tvClients = 1
        model.gameChoice.choose(Self.game)
        let now = Date()
        for (index, line) in Self.lines.enumerated() {
            let age = Double(Self.lines.count - 1 - index)
            model.history.add(source: line.0, translation: line.1, origin: index == 2 ? .engine : .pack, date: now.addingTimeInterval(-9 * age - 2))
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
        let window = ShotWindow(contentRect: NSRect(origin: NSPoint(x: 40, y: 40), size: size), styleMask: style, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(Color.dsBackground)
        window.contentView = NSHostingView(rootView: view.appSurface().modifier(NoScrollEdgeEffect()).environment(\.colorScheme, .dark).environment(\.displayScale, Self.scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity))
        window.setFrame(NSRect(origin: NSPoint(x: 40, y: 40), size: size), display: true)
        window.makeKeyAndOrderFront(nil)
        windows.append(window)
        return window
    }

    /// Pencereyi çerçevesiyle (trafik ışıkları dahil) 2x çizer.
    private func capture(_ window: NSWindow) throws -> CGImage {
        let view = try XCTUnwrap(window.contentView?.superview ?? window.contentView)
        removeEdgeEffects(in: view)
        let bounds = view.bounds
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * Self.scale), pixelsHigh: Int(bounds.height * Self.scale),
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = bounds.size
        view.cacheDisplay(in: bounds, to: rep)
        // İçerik çizilemediyse saydam kalır: boş görüntü sessizce teslim edilmesin.
        let middle = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.alphaComponent ?? 0
        XCTAssertGreaterThan(middle, 0.99, "Pencerenin içeriği çizilmedi")
        return try XCTUnwrap((rep.retagging(with: .sRGB) ?? rep).cgImage)
    }

    /// macOS 26 başlık çubuğunun altına giren kaydırma görünümüne ekran sunucusunda çizilen bir kenar efekti koyar
    /// (NSScrollPocket); `cacheDisplay` onu çizerken altındaki içeriği siler. `show` efekti kapatır, kalan olursa burada
    /// çıkar. Uygulamanın kendi cam çubuğu zaten o kenarın üstünde olduğundan görüntü değişmez.
    private func removeEdgeEffects(in view: NSView) {
        for child in view.subviews {
            if String(describing: type(of: child)).contains("ScrollPocket") { child.removeFromSuperview() } else { removeEdgeEffects(in: child) }
        }
    }

    private struct NoScrollEdgeEffect: ViewModifier {
        func body(content: Content) -> some View {
            if #available(macOS 26, *) { content.scrollEdgeEffectHidden(true, for: .all) } else { content }
        }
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

    private static func windowShape(_ frame: CGRect) -> CGPath {
        CGPath(roundedRect: frame, cornerWidth: 12 * scale, cornerHeight: 12 * scale, transform: nil)
    }

    /// README görüntüsü: pencerenin köşeleri saydam (çizimde köşede pencere çerçevesinin gri zemini kalıyor).
    private func roundedCorners(_ image: CGImage) throws -> CGImage {
        let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.addPath(Self.windowShape(frame))
        context.clip()
        context.draw(image, in: frame)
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
        let shape = Self.windowShape(frame)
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
