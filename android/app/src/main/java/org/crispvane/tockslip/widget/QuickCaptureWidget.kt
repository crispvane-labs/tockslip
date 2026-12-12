// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.widget

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import org.crispvane.tockslip.R

/**
 * Widget 1: Responsive Quick Capture Slip widget (`1x1`, `2x1`, `4x1`) for both Home Screen and
 * Lock Screen (`home_screen|keyguard`). Exposes zero note content while providing 1-tap blank slip
 * capture and search in Tockslip's macOS Light/Dark Aqua colour schemes.
 */
class QuickCaptureWidget : GlanceAppWidget() {
    override val sizeMode: SizeMode = SizeMode.Responsive(
        setOf(COMPACT_1X1, MEDIUM_2X1, WIDE_4X1),
    )

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val palette = TockslipWidgetContract.paletteFor(context)
        val newSlipIntent = TockslipWidgetContract.newSlipIntent(context)
        val searchIntent = TockslipWidgetContract.openSearchIntent(context)

        provideContent {
            QuickCaptureContent(
                palette = palette,
                onNewSlip = actionStartActivity(newSlipIntent),
                onSearch = actionStartActivity(searchIntent),
            )
        }
    }

    companion object {
        private val COMPACT_1X1 = DpSize(56.dp, 56.dp)
        private val MEDIUM_2X1 = DpSize(130.dp, 56.dp)
        private val WIDE_4X1 = DpSize(240.dp, 56.dp)
    }
}

@Composable
private fun QuickCaptureContent(
    palette: TockslipWidgetPalette,
    onNewSlip: androidx.glance.action.Action,
    onSearch: androidx.glance.action.Action,
) {
    val size = LocalSize.current
    Box(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(palette.surface)
            .cornerRadius(20.dp)
            .padding(8.dp),
        contentAlignment = Alignment.Center,
    ) {
        when {
            size.width < 130.dp -> {
                Box(
                    modifier = GlanceModifier
                        .fillMaxSize()
                        .background(palette.primary)
                        .cornerRadius(14.dp)
                        .clickable(onNewSlip),
                    contentAlignment = Alignment.Center,
                ) {
                    Image(
                        provider = ImageProvider(R.drawable.ic_widget_add),
                        contentDescription = "New Slip",
                        colorFilter = ColorFilter.tint(palette.onPrimary),
                        modifier = GlanceModifier.size(26.dp),
                    )
                }
            }
            size.width < 240.dp -> {
                Row(
                    modifier = GlanceModifier.fillMaxSize(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        modifier = GlanceModifier
                            .defaultWeight()
                            .height(42.dp)
                            .background(palette.primary)
                            .cornerRadius(14.dp)
                            .clickable(onNewSlip),
                        contentAlignment = Alignment.Center,
                    ) {
                        Image(
                            provider = ImageProvider(R.drawable.ic_widget_add),
                            contentDescription = "New Slip",
                            colorFilter = ColorFilter.tint(palette.onPrimary),
                            modifier = GlanceModifier.size(22.dp),
                        )
                    }
                    Spacer(GlanceModifier.width(8.dp))
                    Box(
                        modifier = GlanceModifier
                            .size(42.dp)
                            .background(palette.surfaceVariant)
                            .cornerRadius(14.dp)
                            .clickable(onSearch),
                        contentAlignment = Alignment.Center,
                    ) {
                        Image(
                            provider = ImageProvider(R.drawable.ic_widget_search),
                            contentDescription = "Master Search",
                            colorFilter = ColorFilter.tint(palette.onBackground),
                            modifier = GlanceModifier.size(20.dp),
                        )
                    }
                }
            }
            else -> {
                Row(
                    modifier = GlanceModifier.fillMaxSize(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        modifier = GlanceModifier
                            .defaultWeight()
                            .height(42.dp)
                            .background(palette.primary)
                            .cornerRadius(14.dp)
                            .padding(horizontal = 14.dp)
                            .clickable(onNewSlip),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Image(
                            provider = ImageProvider(R.drawable.ic_widget_add),
                            contentDescription = null,
                            colorFilter = ColorFilter.tint(palette.onPrimary),
                            modifier = GlanceModifier.size(18.dp),
                        )
                        Spacer(GlanceModifier.width(6.dp))
                        Text(
                            text = "New Slip",
                            style = TextStyle(
                                color = palette.onPrimary,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.Bold,
                            ),
                            maxLines = 1,
                        )
                    }
                    Spacer(GlanceModifier.width(8.dp))
                    Box(
                        modifier = GlanceModifier
                            .size(42.dp)
                            .background(palette.surfaceVariant)
                            .cornerRadius(14.dp)
                            .clickable(onSearch),
                        contentAlignment = Alignment.Center,
                    ) {
                        Image(
                            provider = ImageProvider(R.drawable.ic_widget_search),
                            contentDescription = "Master Search",
                            colorFilter = ColorFilter.tint(palette.onBackground),
                            modifier = GlanceModifier.size(20.dp),
                        )
                    }
                }
            }
        }
    }
}

class QuickCaptureWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = QuickCaptureWidget()
}
