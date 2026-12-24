// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Ana ekranın tek sorun kartında hangi sorunun gösterileceği (Mac). Kart tek olduğu için sıra önemlidir: çeviri motorunun
/// durumu en başta denetlenirken görüntü, yazı tanıma ve TV sorunlarını gizliyordu; altyazının önünü önce kesen sorun
/// önce söylenir.
public enum HomeIssue: Equatable, Sendable {
    /// Yazı tanıma takıldı; yedek okuyucu da okuyamıyor.
    case readingStuck
    /// Yazı tanıma art arda hata veriyor.
    case readingFailed
    /// Pencereden okunuyor ama Ekran Kaydı izni yok.
    case screenPermission
    /// Görüntü gelmiyor.
    case pictureStopped
    /// Altyazılar yedek okuyucudan geliyor.
    case readingRescued
    /// Altyazı TV'ye gidiyor ama TV uygulaması bağlı değil.
    case tvNotConnected
    /// Çeviri motoru çalışmıyor (bkz. `TranslatorGap`).
    case translator
    /// Görüntü geliyor ama okunan alanda altyazı yok.
    case areaEmpty

    /// Aynı anda görülen belirtiler.
    public struct Signs: Equatable, Sendable {
        public var running = false
        public var demo = false
        public var readingStuck = false
        public var readingFailed = false
        public var screenPermissionMissing = false
        public var pictureStopped = false
        public var readingRescued = false
        public var tvMissing = false
        public var translatorMissing = false
        public var areaEmpty = false

        public init() {}
    }

    /// Gösterilecek sorun. Çeviri sürmüyorken yalnız çeviri motoru söylenir (öbürleri oturum olmadan bilinemez); deneme
    /// modunun örnek satırlarının çevirisi hazır olduğu için orada uyarı yoktur.
    public static func first(_ signs: Signs) -> HomeIssue? {
        if signs.demo { return nil }
        guard signs.running else { return signs.translatorMissing ? .translator : nil }
        if signs.readingStuck { return .readingStuck }
        if signs.readingFailed { return .readingFailed }
        if signs.screenPermissionMissing { return .screenPermission }
        if signs.pictureStopped { return .pictureStopped }
        if signs.readingRescued { return .readingRescued }
        if signs.tvMissing { return .tvNotConnected }
        if signs.translatorMissing { return .translator }
        if signs.areaEmpty { return .areaEmpty }
        return nil
    }
}
