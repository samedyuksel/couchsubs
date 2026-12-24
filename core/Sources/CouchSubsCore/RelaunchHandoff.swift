// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// "CouchSubs'ı Yeniden Başlat" (Mac): yeni kopya, eskisi kapanırken (konsol oturumu, TV, havuz; birkaç saniye) açılıyor ve
/// altyazı portunu dolu bulup yedek porta geçiyordu; adresini bilen TV ve OBS sayfası bağlanamıyordu. Eski kopya
/// kapanmadan önce kimliğini yazar, yenisi altyazı sunucusunu o kapanınca açar.
public enum RelaunchHandoff {
    /// Bundan eski kayıt sayılmaz (yeniden açma tutmadı ya da uygulama sonra açıldı).
    public static let freshSeconds: TimeInterval = 30
    /// Eski kopya en çok bu kadar beklenir.
    public static let limitSeconds: TimeInterval = 10

    /// Eski kopyanın bıraktığı kayıt.
    public static func marker(pid: Int32, now: Date = Date()) -> [String: Double] {
        ["pid": Double(pid), "at": now.timeIntervalSince1970]
    }

    /// Beklenecek eski kopya; yeniden açılış değilse nil.
    public static func waitsFor(_ marker: [String: Double]?, own: Int32, now: Date = Date()) -> Int32? {
        guard let value = marker?["pid"], let at = marker?["at"], let pid = Int32(exactly: value), pid > 0, pid != own else { return nil }
        let age = now.timeIntervalSince1970 - at
        return age >= 0 && age <= freshSeconds ? pid : nil
    }
}
