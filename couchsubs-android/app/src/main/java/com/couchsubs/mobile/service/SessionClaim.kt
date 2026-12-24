// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.service

/**
 * Oturumlar arasında paylaşılan nesnelerin (oynanan oyun, paket dinleyicisi) sahibi. Hızlı Durdur → Başlat'ta eski oturumun
 * kurulumu yenisi başladıktan sonra bitebilir; geç kalan temizlik yeni oturumun nesnelerini bırakıyordu. Yalnız son
 * oturum sahiptir: eskisinin yazması ve bırakması hiçbir şeye dokunmaz.
 */
internal class SessionClaim {
    private var owner: Any? = null

    /** [session] başladı: paylaşılan nesneler artık onun. */
    @Synchronized fun take(session: Any) {
        owner = session
    }

    /** [session] hâlâ sahipse [action] çalışır. */
    @Synchronized fun use(session: Any, action: () -> Unit): Boolean {
        if (owner !== session) return false
        action()
        return true
    }

    /** [session] hâlâ sahipse [action] ile bırakılır; yerine yeni oturum başladıysa dokunulmaz. */
    @Synchronized fun release(session: Any, action: () -> Unit): Boolean {
        if (owner !== session) return false
        owner = null
        action()
        return true
    }
}
