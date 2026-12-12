// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.widget

import android.content.Context
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.lazy.LazyColumn
import androidx.glance.appwidget.lazy.items
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.text.FontFamily
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import org.crispvane.tockslip.R
import org.crispvane.tockslip.storage.VaultRepository

/**
 * Widget 2: Resizable Recent Slips Feed (`4x2` / `4x3`) for both Home Screen and Lock Screen.
 * Pre-loads recent slips directly from [VaultRepository] in [provideGlance] (event-driven refresh,
 * zero background polling) and deep-links straight into any slip on tap.
 */
class RecentSlipsWidget : GlanceAppWidget() {
    override val sizeMode: SizeMode = SizeMode.Responsive(
        setOf(SIZE_4X2, SIZE_4X3),
    )

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val palette = TockslipWidgetContract.paletteFor(context)
        val slips = runCatching {
            VaultRepository(context.applicationContext).listSlips().slips.take(MAX_RECENT_ITEMS)
        }.getOrDefault(emptyList())
        val newSlipAction = actionStartActivity(TockslipWidgetContract.newSlipIntent(context))

        provideContent {
            Column(
                modifier = GlanceModifier
                    .fillMaxSize()
                    .background(palette.surface)
                    .cornerRadius(20.dp)
                    .padding(14.dp),
            ) {
                Row(
                    modifier = GlanceModifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "Tockslip",
                        style = TextStyle(
                            color = palette.onBackground,
                            fontSize = 15.sp,
                            fontWeight = FontWeight.Bold,
                        ),
                        modifier = GlanceModifier.defaultWeight(),
                    )
                    Box(
                        modifier = GlanceModifier
                            .size(30.dp)
                            .background(palette.primary)
                            .cornerRadius(10.dp)
                            .clickable(newSlipAction),
                        contentAlignment = Alignment.Center,
                    ) {
                        Image(
                            provider = ImageProvider(R.drawable.ic_widget_add),
                            contentDescription = "New Slip",
                            colorFilter = ColorFilter.tint(palette.onPrimary),
                            modifier = GlanceModifier.size(18.dp),
                        )
                    }
                }
                Spacer(GlanceModifier.height(10.dp))
                if (slips.isEmpty()) {
                    Box(
                        modifier = GlanceModifier
                            .fillMaxSize()
                            .clickable(newSlipAction),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = "No slips yet — tap + to capture",
                            style = TextStyle(
                                color = palette.onSurfaceVariant,
                                fontSize = 13.sp,
                            ),
                        )
                    }
                } else {
                    LazyColumn(modifier = GlanceModifier.fillMaxSize()) {
                        items(slips, itemId = { it.id.hashCode().toLong() }) { slip ->
                            val openAction = actionStartActivity(
                                TockslipWidgetContract.openSlipIntent(context, slip.id),
                            )
                            Column(
                                modifier = GlanceModifier
                                    .fillMaxWidth()
                                    .padding(vertical = 4.dp)
                                    .background(palette.background)
                                    .cornerRadius(10.dp)
                                    .padding(horizontal = 10.dp, vertical = 8.dp)
                                    .clickable(openAction),
                            ) {
                                Text(
                                    text = formatSlipWidgetTitle(slip),
                                    style = TextStyle(
                                        color = palette.onBackground,
                                        fontSize = 13.sp,
                                        fontFamily = FontFamily.Monospace,
                                        fontWeight = FontWeight.Medium,
                                    ),
                                    maxLines = 1,
                                )
                                Text(
                                    text = slip.relativeFilename.substringAfterLast("/"),
                                    style = TextStyle(
                                        color = palette.onSurfaceVariant,
                                        fontSize = 10.sp,
                                        fontFamily = FontFamily.Monospace,
                                    ),
                                    maxLines = 1,
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    companion object {
        private const val MAX_RECENT_ITEMS = 6
        private val SIZE_4X2 = DpSize(240.dp, 110.dp)
        private val SIZE_4X3 = DpSize(240.dp, 180.dp)
    }
}

class RecentSlipsWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = RecentSlipsWidget()
}
