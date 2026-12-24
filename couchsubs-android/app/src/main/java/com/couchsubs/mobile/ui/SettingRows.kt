// SPDX-License-Identifier: AGPL-3.0-only
// Ayarlar'daki sürüm ve durum satırları: kökte "Uygulama Sürümü", Cihazlar › TV kartında "TV Uygulaması" (iPhone ile aynı
// biçim: ad, altında sürüm ve durum, sağda duruma göre eylem) ve TV girişinin (HDMI) neden seçilemediği.
package com.couchsubs.mobile.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.couchsubs.mobile.BuildConfig
import com.couchsubs.mobile.R
import com.couchsubs.mobile.tv.InstalledTv
import com.couchsubs.mobile.tv.TvAppStatus
import com.couchsubs.mobile.tv.TvAppUpdate
import com.couchsubs.mobile.tv.TvBrand
import com.couchsubs.mobile.update.AppUpdate
import com.couchsubs.mobile.update.AppUpdateRule
import com.couchsubs.mobile.update.AppUpdateState

/** Sürüm satırındaki durum: güncel (yeşil tik), güncelleme var (amber), kurulu değil (ikincil). */
enum class VersionStatus { UP_TO_DATE, UPDATE, NOT_INSTALLED }

/**
 * Ad, altında sürüm ve durum, sağda eylem. Bilinmeyen durum yazılmaz ([status] null); [action] null ise düğme yok. Ekran
 * okuyucu ad, sürüm ve durumu birlikte okur. Çok büyük yazıda düğme altta, kart boyunca.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun VersionRow(title: String, version: String?, status: VersionStatus?, action: String?, onAction: () -> Unit = {}) {
    val labels: @Composable (Modifier) -> Unit = { modifier ->
        Column(modifier.semantics(mergeDescendants = true) { }, verticalArrangement = Arrangement.spacedBy(Tokens.Space.hair)) {
            Text(title, style = Tokens.Type.headline, color = Tokens.Color.text)
            if (version != null || status != null) FlowRow(horizontalArrangement = Arrangement.spacedBy(Tokens.Space.inline)) {
                version?.let { Text(it, style = Tokens.Type.captionNumeric, color = Tokens.Color.secondary) }
                when (status) {
                    VersionStatus.UP_TO_DATE -> Row(verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(Tokens.Space.hair)) {
                        Icon(Icons.Filled.Check, null, tint = Tokens.Color.successText, modifier = Modifier.size(16.dp))
                        Text(stringResource(R.string.app_up_to_date), style = Tokens.Type.caption, color = Tokens.Color.successText)
                    }
                    VersionStatus.UPDATE -> Text(stringResource(R.string.app_update_available), style = Tokens.Type.caption, color = Tokens.Color.accentText)
                    VersionStatus.NOT_INSTALLED -> Text(stringResource(R.string.tv_app_not_installed), style = Tokens.Type.caption, color = Tokens.Color.secondary)
                    null -> {}
                }
            }
        }
    }
    if (action != null && LocalDensity.current.fontScale >= 1.5f) {
        Column(Modifier.fillMaxWidth().padding(vertical = Tokens.Space.inline), verticalArrangement = Arrangement.spacedBy(Tokens.Space.gap)) {
            labels(Modifier.fillMaxWidth())
            PerdeButton(action, ButtonKind.SECONDARY, onClick = onAction)
        }
        return
    }
    Row(Modifier.fillMaxWidth().heightIn(min = Tokens.Control.row).padding(vertical = Tokens.Space.inline),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Tokens.Space.gap)) {
        labels(Modifier.weight(1f))
        action?.let { PerdeButton(it, ButtonKind.SECONDARY, fullWidth = false, onClick = onAction) }
    }
}

/** Ayarlar kökü, hesap kartlarının altında: uygulamanın sürümü ve Play'deki durumu ([AppUpdate]); "Güncelle" Play sayfasını açar. */
@Composable
internal fun AppVersionRow() {
    val context = LocalContext.current
    LaunchedEffect(Unit) { AppUpdate.refresh(context) }
    val state by AppUpdate.state.collectAsState()
    AppVersionTile(AppUpdateRule.shownVersion(BuildConfig.VERSION_NAME), state) { AppUpdate.openStore(context) }
}

/** [AppVersionRow]'un görünümü (ekran görüntüsü testi de bunu çizer). */
@Composable
internal fun AppVersionTile(version: String, state: AppUpdateState, onUpdate: () -> Unit = {}) {
    Tile(Modifier.fillMaxWidth(), spacing = 0.dp) {
        VersionRow(stringResource(R.string.app_version), version, when (state) {
            AppUpdateState.UP_TO_DATE -> VersionStatus.UP_TO_DATE
            AppUpdateState.AVAILABLE -> VersionStatus.UPDATE
            AppUpdateState.UNKNOWN -> null
        }, if (state == AppUpdateState.AVAILABLE) stringResource(R.string.app_update) else null, onUpdate)
    }
}

/** "TV Uygulaması" satırının içeriği; [playVersion]: TV'nin Play Store'undan güncellenecek kopyanın sürümü. */
internal data class TvAppRowState(val version: String?, val status: VersionStatus?, val action: Action, val playVersion: String? = null) {
    enum class Action(val title: Int) { INSTALL(R.string.tv_app_install), UPDATE(R.string.app_update), REINSTALL(R.string.tv_app_reinstall) }

    companion object {
        /**
         * [paired]: TV seçili. [saved]: kayıtlı TV'de bilinen sürüm; [running]: bağlı TV uygulamasının bildirdiği sürüm.
         * Sürüm bilinmiyor ve uygulama hiç bağlanmadıysa durum yazılmaz, "Kur" önerilir.
         */
        fun of(paired: Boolean, saved: String?, running: String?, connected: Boolean, status: TvAppStatus): TvAppRowState {
            if (status is TvAppStatus.Outdated)
                return TvAppRowState(status.installed, VersionStatus.UPDATE, Action.UPDATE, status.installed.takeIf { status.fromPlay })
            if (!paired) return TvAppRowState(null, VersionStatus.NOT_INSTALLED, Action.INSTALL)
            if (status is TvAppStatus.UpToDate && status.version.isNotEmpty())
                return TvAppRowState(status.version, VersionStatus.UP_TO_DATE, Action.REINSTALL)
            // LG: TV eski sürümü çalıştırmayı sürdürüyor; çalışan sürüm yazılır.
            val version = (status as? TvAppStatus.RunningStale)?.running ?: listOf(saved, running).firstOrNull { !it.isNullOrEmpty() }
            return TvAppRowState(version, null, if (version != null || connected) Action.REINSTALL else Action.INSTALL)
        }
    }
}

/** Cihazlar › TV kartında tek satır: TV uygulamasının sürümü, durumu ve Kur / Güncelle / Yeniden Kur (kurulum ekranını açar). */
@Composable
internal fun TvAppRow(tv: InstalledTv?, paired: Boolean, connected: Boolean, onInstall: () -> Unit) {
    val status by TvAppUpdate.status.collectAsState()
    val row = TvAppRowState.of(paired, tv?.version, TvAppUpdate.runningVersion, connected, status)
    VersionRow(stringResource(R.string.tv_app), row.version, row.status, stringResource(row.action.title), onInstall)
    // Play'den kurulmuş TV uygulaması TV'deki Play Store'dan güncellenir (ana ekrandaki öneriyle aynı metin).
    row.playVersion?.let { Text(stringResource(R.string.tvapp_update_play_body, it), style = Tokens.Type.caption, color = Tokens.Color.secondary) }
    (status as? TvAppStatus.RunningStale)?.let {
        Text(stringResource(R.string.tvapp_stale_running, it.running), style = Tokens.Type.caption, color = Tokens.Color.secondary)
    }
}

/** TV girişi (HDMI) seçimi neden kullanılamıyor; [AVAILABLE] ise kullanılır (AppSettings.asksTvInput ile aynı koşullar). */
internal enum class TvInputUse(val reason: Int?) {
    AVAILABLE(null), NEEDS_TV(R.string.ss_hdmi_needs_tv), ANDROID_TV(R.string.ss_hdmi_android_tv), NOT_ON_TV(R.string.ss_hdmi_applies_tv);

    companion object {
        /** [awaitsTv]: adresi bilinmeyen TV seçili (yalnız Android TV böyle seçilir). */
        fun of(brand: TvBrand?, awaitsTv: Boolean, showsOnTv: Boolean): TvInputUse = when {
            brand == TvBrand.ANDROID_TV || (brand == null && awaitsTv) -> ANDROID_TV
            brand == null -> NEEDS_TV
            !showsOnTv -> NOT_ON_TV
            else -> AVAILABLE
        }
    }
}
