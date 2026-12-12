// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.widget

import android.content.Context
import android.content.Intent
import androidx.compose.ui.graphics.Color
import androidx.core.content.edit
import androidx.glance.appwidget.updateAll
import androidx.glance.color.ColorProvider
import androidx.glance.unit.ColorProvider as GlanceColorProvider
import org.crispvane.tockslip.MainActivity
import org.crispvane.tockslip.storage.SlipRecord
import org.crispvane.tockslip.ui.TockslipMacDarkColors
import org.crispvane.tockslip.ui.TockslipMacLightColors

/**
 * Shared deep-link contract, macOS Light/Dark Aqua Glance color palette, pinned-slip ID store,
 * and event-driven widget refresh dispatcher (zero periodic polling, zero extra permissions).
 */
object TockslipWidgetContract {
    const val EXTRA_WIDGET_ACTION = "org.crispvane.tockslip.extra.WIDGET_ACTION"
    const val EXTRA_SLIP_ID = "org.crispvane.tockslip.extra.SLIP_ID"

    const val ACTION_NEW_SLIP = "new_slip"
    const val ACTION_OPEN_SEARCH = "open_search"
    const val ACTION_OPEN_SLIP = "open_slip"

    private const val PREFS_UI = "tockslip_ui_prefs"
    private const val KEY_DARK_MODE = "dark_mode_enabled"

    fun newSlipIntent(context: Context): Intent =
        Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_WIDGET_ACTION, ACTION_NEW_SLIP)
        }

    fun openSearchIntent(context: Context): Intent =
        Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_WIDGET_ACTION, ACTION_OPEN_SEARCH)
        }

    fun openSlipIntent(context: Context, slipId: String): Intent =
        Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_WIDGET_ACTION, ACTION_OPEN_SLIP)
            putExtra(EXTRA_SLIP_ID, slipId)
        }

    fun readDarkModeOverride(context: Context): Boolean? {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_UI, Context.MODE_PRIVATE)
        return if (prefs.contains(KEY_DARK_MODE)) prefs.getBoolean(KEY_DARK_MODE, false) else null
    }

    fun paletteFor(context: Context): TockslipWidgetPalette {
        val override = readDarkModeOverride(context)
        fun adaptive(light: Color, dark: Color): GlanceColorProvider = when (override) {
            true -> ColorProvider(day = dark, night = dark)
            false -> ColorProvider(day = light, night = light)
            null -> ColorProvider(day = light, night = dark)
        }
        return TockslipWidgetPalette(
            surface = adaptive(TockslipMacLightColors.surface, TockslipMacDarkColors.surface),
            background = adaptive(TockslipMacLightColors.background, TockslipMacDarkColors.background),
            surfaceVariant = adaptive(TockslipMacLightColors.surfaceVariant, TockslipMacDarkColors.surfaceVariant),
            primary = adaptive(TockslipMacLightColors.primary, TockslipMacDarkColors.primary),
            onPrimary = adaptive(TockslipMacLightColors.onPrimary, TockslipMacDarkColors.onPrimary),
            onBackground = adaptive(TockslipMacLightColors.onBackground, TockslipMacDarkColors.onBackground),
            onSurfaceVariant = adaptive(TockslipMacLightColors.onSurfaceVariant, TockslipMacDarkColors.onSurfaceVariant),
        )
    }

    suspend fun updateAllWidgets(context: Context) {
        val appContext = context.applicationContext
        runCatching { QuickCaptureWidget().updateAll(appContext) }
        runCatching { RecentSlipsWidget().updateAll(appContext) }
        runCatching { PinnedSlipWidget().updateAll(appContext) }
    }
}

data class TockslipWidgetPalette(
    val surface: GlanceColorProvider,
    val background: GlanceColorProvider,
    val surfaceVariant: GlanceColorProvider,
    val primary: GlanceColorProvider,
    val onPrimary: GlanceColorProvider,
    val onBackground: GlanceColorProvider,
    val onSurfaceVariant: GlanceColorProvider,
)

/** Stores only the pinned slip ID per appWidgetId (never raw note body text). */
object PinnedSlipStore {
    private const val PREFS_WIDGET = "tockslip_widget_prefs"
    private const val KEY_PREFIX = "pinned_slip_"

    fun getPinnedSlipId(context: Context, appWidgetId: Int): String? {
        return context.applicationContext
            .getSharedPreferences(PREFS_WIDGET, Context.MODE_PRIVATE)
            .getString("$KEY_PREFIX$appWidgetId", null)
    }

    fun setPinnedSlipId(context: Context, appWidgetId: Int, slipId: String) {
        context.applicationContext
            .getSharedPreferences(PREFS_WIDGET, Context.MODE_PRIVATE)
            .edit { putString("$KEY_PREFIX$appWidgetId", slipId) }
    }

    fun clearPinnedSlipId(context: Context, appWidgetId: Int) {
        context.applicationContext
            .getSharedPreferences(PREFS_WIDGET, Context.MODE_PRIVATE)
            .edit { remove("$KEY_PREFIX$appWidgetId") }
    }
}

/** Returns Line-1 plain title (up to 64 chars), falling back to the slip filename. */
internal fun formatSlipWidgetTitle(slip: SlipRecord): String {
    val line1 = slip.content
        .lineSequence()
        .firstOrNull { it.isNotBlank() }
        ?.trim()
        .orEmpty()
    return if (line1.isNotEmpty()) line1.take(64) else slip.relativeFilename.substringAfterLast("/")
}

/** Returns a bounded plain-text snippet for the Pinned Single Slip widget. */
internal fun formatSlipWidgetSnippet(
    slip: SlipRecord,
    maxLines: Int = 8,
    maxChars: Int = 480,
): String {
    val text = slip.content.trim()
    if (text.isEmpty()) return slip.relativeFilename.substringAfterLast("/")
    val joined = text.lineSequence().take(maxLines).joinToString("\n")
    return if (joined.length > maxChars) "${joined.take(maxChars)}…" else joined
}
