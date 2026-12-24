// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

public extension LGTV {
    /// Kurulumun TV listesi: aramada bulunanlar, ardından elle yazılıp aramada bulunmayanlar. Arama sonucu listenin yerine
    /// geçtiği için IP adresiyle eklenen TV arama bitince ya da "Yeniden Ara"da kayboluyordu.
    static func merged(found: [LGTV], manual: [LGTV]) -> [LGTV] {
        found + manual.filter { typed in !found.contains { $0.host == typed.host } }
    }
}
