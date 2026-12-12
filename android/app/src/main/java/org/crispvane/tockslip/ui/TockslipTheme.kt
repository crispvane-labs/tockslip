// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

// High-contrast monochrome black/white colour schemes matching macOS Dark Aqua & Light Aqua
// (colour-blind and vision-impaired accessible: zero chromatic blue/red text or accents).
internal val TockslipMacDarkColors = darkColorScheme(
    primary = Color(0xFFFFFFFF),          // Pure white text, ATX headers, cursor, badges, controls (Dark Mode)
    onPrimary = Color(0xFF1E1E1E),        // High-contrast dark charcoal on white controls/buttons
    secondary = Color(0xFFE5E5EA),        // Neutral light monochrome accent
    onSecondary = Color(0xFF1E1E1E),
    tertiary = Color(0xFFD1D1D6),
    onTertiary = Color(0xFF1E1E1E),
    background = Color(0xFF1E1E1E),       // macOS NSColor.textBackgroundColor (Dark Aqua)
    onBackground = Color(0xFFFFFFFF),     // Pure white body text (16.4:1 AAA contrast)
    surface = Color(0xFF282828),          // macOS NSColor.windowBackgroundColor (Dark Aqua)
    onSurface = Color(0xFFFFFFFF),
    surfaceVariant = Color(0xFF3A3A3C),   // macOS elevated control surface (Dark Aqua)
    onSurfaceVariant = Color(0xFFB5B5BA), // High-contrast neutral secondary text (>7:1 AAA on #282828)
    outline = Color(0xFF636366),
    error = Color(0xFFFFFFFF),            // High-contrast inverted monochrome banner (colour-blind safe)
    onError = Color(0xFF1E1E1E),
)

internal val TockslipMacLightColors = lightColorScheme(
    primary = Color(0xFF000000),          // Pure black text, ATX headers, cursor, badges, controls (Light Mode)
    onPrimary = Color(0xFFFFFFFF),        // Pure white on black controls/buttons
    secondary = Color(0xFF2C2C2E),        // Neutral dark monochrome accent
    onSecondary = Color(0xFFFFFFFF),
    tertiary = Color(0xFF48484A),
    onTertiary = Color(0xFFFFFFFF),
    background = Color(0xFFFFFFFF),       // macOS NSColor.textBackgroundColor (Light Aqua)
    onBackground = Color(0xFF000000),     // Pure black body text (21:1 AAA contrast)
    surface = Color(0xFFF5F5F7),          // macOS NSColor.windowBackgroundColor (Light Aqua)
    onSurface = Color(0xFF000000),
    surfaceVariant = Color(0xFFE5E5EA),   // macOS control surface (Light Aqua)
    onSurfaceVariant = Color(0xFF48484A), // High-contrast neutral secondary text (>8:1 AAA on #F5F5F7)
    outline = Color(0xFF8E8E93),
    error = Color(0xFF000000),            // High-contrast inverted monochrome banner (21:1 AAA, colour-blind safe)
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
