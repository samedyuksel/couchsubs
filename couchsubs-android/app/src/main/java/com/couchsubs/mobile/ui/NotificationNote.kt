// SPDX-License-Identifier: AGPL-3.0-only
// Bildirim izni yokken Ayarlar › Uygulama'daki anahtarlar açık görünmez; altlarında ne yapılacağı yazar.
package com.couchsubs.mobile.ui

import android.Manifest
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.util.Log
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.stringResource
import com.couchsubs.mobile.R
import com.couchsubs.mobile.service.NotificationAccess

/** [allowed] bildirimler gelir mi; [request] izni ister, sistem soramıyorsa bildirim ayarlarını açar. */
internal class NotificationAccessState(val allowed: Boolean, val request: () -> Unit)

/** Sistem ayarlarından dönülünce (pencere yeniden odak alınca) izne yeniden bakılır. */
@Composable
internal fun rememberNotificationAccess(): NotificationAccessState {
    val context = LocalContext.current
    var allowed by remember { mutableStateOf(NotificationAccess.allowed(context)) }
    val focused = LocalWindowInfo.current.isWindowFocused
    LaunchedEffect(focused) { if (focused) allowed = NotificationAccess.allowed(context) }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        allowed = NotificationAccess.allowed(context)
    }
    return NotificationAccessState(allowed) {
        if (NotificationAccess.shouldAsk(context)) launcher.launch(Manifest.permission.POST_NOTIFICATIONS)
        else if (!NotificationAccess.allowed(context)) openNotificationSettings(context)
    }
}

/** Bildirim isteniyor ama telefonda kapalı: neden gelmediği ve ayara giden düğme (izin ikinci kez reddedilince sistem sormaz). */
@Composable
internal fun NotificationBlockedNote() {
    val context = LocalContext.current
    Tile(Modifier.fillMaxWidth()) {
        Text(stringResource(R.string.notify_blocked), style = Tokens.Type.caption, color = Tokens.Color.secondary)
        GhostButton(stringResource(R.string.notify_open_settings)) { openNotificationSettings(context) }
    }
}

private fun openNotificationSettings(context: Context) {
    try {
        context.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    } catch (error: RuntimeException) {
        Log.w("CouchSubsNotify", "Bildirim ayarları açılamadı", error)
    }
}
