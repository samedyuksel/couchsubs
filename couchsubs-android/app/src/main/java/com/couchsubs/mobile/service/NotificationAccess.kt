// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.service

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build

/**
 * Bildirim izni. Yokken bağlantı kopması ve yeni paket bildirimleri hiç gelmez, çevirinin kalıcı bildirimi (Durdur düğmesi)
 * de görünmez. Android 13+ izni çeviri başlatılırken ya da bildirim anahtarı açılırken sorar; daha eski sürümlerde kullanıcı
 * bildirimleri sistem ayarlarından kapatmış olabilir.
 */
object NotificationAccess {
    /** Bildirimler gelir mi (Android 13+ üzerinde izin verilmemişse sistem de "kapalı" der). */
    fun allowed(context: Context): Boolean =
        context.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() != false

    /** İzin sistem penceresiyle istenebilir mi (Android 13+ ve verilmemiş). */
    fun shouldAsk(context: Context): Boolean = shouldAsk(Build.VERSION.SDK_INT,
        granted = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)

    internal fun shouldAsk(sdk: Int, granted: Boolean): Boolean = sdk >= Build.VERSION_CODES.TIRAMISU && !granted
}
