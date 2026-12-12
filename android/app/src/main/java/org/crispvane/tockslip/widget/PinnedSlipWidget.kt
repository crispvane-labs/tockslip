// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.widget

import android.content.Context
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.text.FontFamily
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import org.crispvane.tockslip.storage.VaultRepository

/**
 * Widget 3: Configurable Pinned Single Slip Card (`2x2`, `4x2`, `4x3`) for both Home Screen and
 * Lock Screen (`home_screen|keyguard`). Renders a pinned plain-text Markdown slip in monospace
 * typography styled with macOS Light/Dark Aqua colour schemes.
 */
class PinnedSlipWidget : GlanceAppWidget() {
    override val sizeMode: SizeMode = SizeMode.Responsive(
        setOf(SIZE_2X2, SIZE_4X2, SIZE_4X3),
    )

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val palette = TockslipWidgetContract.paletteFor(context)
        val appWidgetId = runCatching {
            GlanceAppWidgetManager(context).getAppWidgetId(id)
        }.getOrDefault(-1)
        val pinnedId = if (appWidgetId >= 0) {
            PinnedSlipStore.getPinnedSlipId(context, appWidgetId)
        } else {
            null
        }
        val slip = if (!pinnedId.isNullOrBlank()) {
            runCatching {
                VaultRepository(context.applicationContext)
                    .listSlips()
                    .slips
                    .firstOrNull { it.id == pinnedId }
            }.getOrNull()
        } else {
            null
        }

        val tapAction = if (slip != null) {
            actionStartActivity(TockslipWidgetContract.openSlipIntent(context, slip.id))
        } else {
            actionStartActivity(TockslipWidgetContract.newSlipIntent(context))
        }

        provideContent {
            val size = LocalSize.current
            val maxLines = if (size.height >= 160.dp) 10 else 5
            Column(
                modifier = GlanceModifier
                    .fillMaxSize()
                    .background(palette.surface)
                    .cornerRadius(20.dp)
                    .padding(14.dp)
                    .clickable(tapAction),
            ) {
                if (slip == null) {
                    Box(
                        modifier = GlanceModifier.fillMaxSize(),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = "Tap to open Tockslip or reconfigure pinned slip",
                            style = TextStyle(
                                color = palette.onSurfaceVariant,
                                fontSize = 12.sp,
                            ),
                        )
                    }
                } else {
                    Text(
                        text = formatSlipWidgetTitle(slip),
                        style = TextStyle(
                            color = palette.primary,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Bold,
                        ),
                        maxLines = 1,
                    )
                    Spacer(GlanceModifier.height(6.dp))
                    Text(
                        text = formatSlipWidgetSnippet(slip, maxLines = maxLines),
                        style = TextStyle(
                            color = palette.onBackground,
                            fontSize = 12.5.sp,
                            fontFamily = FontFamily.Monospace,
                        ),
                        maxLines = maxLines,
                    )
                }
            }
        }
    }

    companion object {
        private val SIZE_2X2 = DpSize(120.dp, 120.dp)
        private val SIZE_4X2 = DpSize(240.dp, 120.dp)
        private val SIZE_4X3 = DpSize(240.dp, 180.dp)
    }
}

class PinnedSlipWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = PinnedSlipWidget()

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        for (id in appWidgetIds) {
            PinnedSlipStore.clearPinnedSlipId(context, id)
        }
    }
}
