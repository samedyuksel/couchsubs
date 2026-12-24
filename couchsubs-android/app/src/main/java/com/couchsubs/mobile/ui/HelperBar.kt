// SPDX-License-Identifier: AGPL-3.0-only
// Çeviri ekranının altındaki küçük yardımcı düğmeler (Altyazı Ekranı, TV'de Dene, Ekranı Çevir, Ekranı Karart): tek satır,
// eşit genişlik, simge üstte ad altta, ana düğmenin üstünde. Alt bölüm ekranın küçük bir payında kalır; önceden iki sıra büyük düğme canlı
// çevirinin yerini yiyordu. iPhone ile aynı sıra ve adlar.
package com.couchsubs.mobile.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

/** Bir yardımcı düğme; ekran okuyucu her zaman tam adı ([title]) okur, tam adı sığmayan düğmede [short] görünür. */
internal class HelperAction(val icon: ImageVector, val title: String, val short: String, val active: Boolean = false, val onClick: () -> Unit)

/** Yardımcı satırın yazı biçimi (saf işlev, testli): [full] sırasıyla her düğmede tam ad mı, [scale] hepsinin ortak yazı ölçeği. */
internal data class HelperFit(val full: List<Boolean>, val scale: Float) {
    companion object {
        /** Büyük yazıda ad en çok bu kadar küçülür (sonrası "…"). */
        const val MIN_SCALE = 0.5f

        /**
         * [room]: bir düğmede yazıya kalan genişlik; [titles]: tam adların genişliği, [short]: verilen ölçekte o düğmenin kısa
         * adı (aynı birim; Android'in büyük yazı eğrisi doğrusal olmadığından her ölçekte yeniden ölçülür). Tam adı sığmayan
         * düğme kısa adıyla yazılır; kısa ad da sığmazsa satırın bütün yazıları birlikte küçülür.
         */
        fun of(room: Float, titles: List<Float>, short: (Int, Float) -> Float): HelperFit {
            val full = titles.map { it <= room }
            var scale = 1f
            while (scale > MIN_SCALE && full.indices.any { !full[it] && short(it, scale) > room }) scale = (scale - 0.05f).coerceAtLeast(MIN_SCALE)
            return HelperFit(full, scale)
        }
    }
}

private val ICON = 20.dp

@Composable
internal fun HelperBar(actions: List<HelperAction>) {
    if (actions.isEmpty()) return
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val style = Tokens.Type.label
    val shape = RoundedCornerShape(Tokens.Radius.tileSmall)
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val gap = Tokens.Space.inline
        val room = with(density) { ((maxWidth - gap * (actions.size - 1)) / actions.size - Tokens.Space.titleToBody * 2).toPx() }
        val fit = remember(actions.map { it.title to it.short }, room, density.fontScale) {
            // Ölçüm payı: yuvarlama yüzünden sığan ad "…" ile bitmesin.
            fun width(name: String, scale: Float = 1f) =
                measurer.measure(name, style.copy(fontSize = style.fontSize * scale), maxLines = 1, softWrap = false).size.width + 1f
            HelperFit.of(room, actions.map { width(it.title) }) { index, scale -> width(actions[index].short, scale) }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(gap)) {
            actions.forEachIndexed { index, action ->
                val interaction = remember { MutableInteractionSource() }
                val pressed by interaction.collectIsPressedAsState()
                val color = if (action.active) Tokens.Color.accentText else Tokens.Color.text
                Column(
                    Modifier.weight(1f).heightIn(min = 56.dp).clip(shape)
                        .background(if (pressed) Tokens.Color.surfaceHigh else Tokens.Color.surface, shape)
                        .border(1.dp, if (action.active) Tokens.Color.accentRing else Tokens.Color.border, shape)
                        .clickable(interaction, indication = null, role = Role.Button, onClick = action.onClick)
                        .semantics { contentDescription = action.title }
                        .padding(horizontal = Tokens.Space.titleToBody, vertical = Tokens.Space.titleToBody),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(Tokens.Space.hair, Alignment.CenterVertically),
                ) {
                    Icon(action.icon, null, tint = color, modifier = Modifier.size(ICON))
                    Text(if (fit.full[index]) action.title else action.short, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        style = style.copy(fontSize = style.fontSize * fit.scale, lineHeight = style.lineHeight * fit.scale),
                        modifier = Modifier.clearAndSetSemantics { })
                }
            }
        }
    }
}
