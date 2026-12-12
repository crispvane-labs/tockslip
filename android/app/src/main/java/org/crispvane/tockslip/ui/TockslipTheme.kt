// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

// Strict pure black/white colour schemes for maximum readability and accessibility
// across Dark Mode (#000000 / #FFFFFF) and Light Mode (#FFFFFF / #000000),
// paired with crisp monochrome outlines on all bars, menus, dialogs, fields, and widgets.
internal val TockslipMacDarkColors = darkColorScheme(
    primary = Color(0xFFFFFFFF),          // Pure white text, ATX headers, cursor, badges, controls
    onPrimary = Color(0xFF000000),        // Pure black on white controls
    secondary = Color(0xFFFFFFFF),
    onSecondary = Color(0xFF000000),
    tertiary = Color(0xFFFFFFFF),
    onTertiary = Color(0xFF000000),
    background = Color(0xFF000000),       // Pure black canvas (21:1 WCAG AAA with #FFFFFF)
    onBackground = Color(0xFFFFFFFF),
    surface = Color(0xFF000000),          // Pure black bars, menus, sheets, dialogs
    onSurface = Color(0xFFFFFFFF),
    surfaceVariant = Color(0xFF000000),
    onSurfaceVariant = Color(0xFFFFFFFF),
    surfaceContainerLowest = Color(0xFF000000),
    surfaceContainerLow = Color(0xFF000000),
    surfaceContainer = Color(0xFF000000),
    surfaceContainerHigh = Color(0xFF000000),
    surfaceContainerHighest = Color(0xFF000000),
    outline = Color(0xFFFFFFFF),          // Crisp white outlines for readability on pure black
    outlineVariant = Color(0xFF555555),   // Monochrome list dividers
    error = Color(0xFFFFFFFF),            // High-contrast inverted monochrome banner
    onError = Color(0xFF000000),
)

internal val TockslipMacLightColors = lightColorScheme(
    primary = Color(0xFF000000),          // Pure black text, ATX headers, cursor, badges, controls
    onPrimary = Color(0xFFFFFFFF),        // Pure white on black controls
    secondary = Color(0xFF000000),
    onSecondary = Color(0xFFFFFFFF),
    tertiary = Color(0xFF000000),
    onTertiary = Color(0xFFFFFFFF),
    background = Color(0xFFFFFFFF),       // Pure white canvas (21:1 WCAG AAA with #000000)
    onBackground = Color(0xFF000000),
    surface = Color(0xFFFFFFFF),          // Pure white bars, menus, sheets, dialogs
    onSurface = Color(0xFF000000),
    surfaceVariant = Color(0xFFFFFFFF),
    onSurfaceVariant = Color(0xFF000000),
    surfaceContainerLowest = Color(0xFFFFFFFF),
    surfaceContainerLow = Color(0xFFFFFFFF),
    surfaceContainer = Color(0xFFFFFFFF),
    surfaceContainerHigh = Color(0xFFFFFFFF),
    surfaceContainerHighest = Color(0xFFFFFFFF),
    outline = Color(0xFF000000),          // Crisp black outlines for readability on pure white
    outlineVariant = Color(0xFFB0B0B0),   // Monochrome list dividers
    error = Color(0xFF000000),            // High-contrast inverted monochrome banner
    onError = Color(0xFFFFFFFF),
)

// Dedicated macOS systemBlue background tokens for the primary Create New Note (+) button
// while keeping all text, headers, badges, and surfaces strictly monochrome black/white.
internal val TockslipMacDarkBlue = Color(0xFF0A84FF)   // macOS systemBlue (Dark Aqua)
internal val TockslipMacLightBlue = Color(0xFF007AFF)  // macOS systemBlue (Light Aqua)

internal fun tockslipNewNoteButtonColor(darkTheme: Boolean): Color =
    if (darkTheme) TockslipMacDarkBlue else TockslipMacLightBlue

@Composable
fun TockslipTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    content: @Composable () -> Unit,
) {
    MaterialTheme(
        colorScheme = if (darkTheme) TockslipMacDarkColors else TockslipMacLightColors,
        content = content,
    )
}
