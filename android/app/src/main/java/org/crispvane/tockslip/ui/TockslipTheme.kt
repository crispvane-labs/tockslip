// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

// macOS Dark Aqua & Light Aqua colour schemes (matching AppKit NSColor semantics).
internal val TockslipMacDarkColors = darkColorScheme(
    primary = Color(0xFF0A84FF),         // macOS systemBlue (Dark Aqua)
    onPrimary = Color(0xFFFFFFFF),
    background = Color(0xFF1E1E1E),      // macOS NSColor.textBackgroundColor (Dark Aqua)
    onBackground = Color(0xFFF5F5F7),    // macOS NSColor.textColor (Dark Aqua)
    surface = Color(0xFF282828),         // macOS NSColor.windowBackgroundColor (Dark Aqua)
    onSurface = Color(0xFFF5F5F7),
    surfaceVariant = Color(0xFF3A3A3C),  // macOS elevated control surface (Dark Aqua)
    onSurfaceVariant = Color(0xFF98989D), // macOS secondaryLabelColor (Dark Aqua)
    error = Color(0xFFFF453A),           // macOS systemRed (Dark Aqua)
    onError = Color(0xFFFFFFFF),
)

internal val TockslipMacLightColors = lightColorScheme(
    primary = Color(0xFF007AFF),         // macOS systemBlue (Light Aqua)
    onPrimary = Color(0xFFFFFFFF),
    background = Color(0xFFFFFFFF),      // macOS NSColor.textBackgroundColor (Light Aqua)
    onBackground = Color(0xFF1D1D1F),    // macOS NSColor.textColor (Light Aqua)
    surface = Color(0xFFF5F5F7),         // macOS NSColor.windowBackgroundColor (Light Aqua)
    onSurface = Color(0xFF1D1D1F),
    surfaceVariant = Color(0xFFE5E5EA),  // macOS control surface (Light Aqua)
    onSurfaceVariant = Color(0xFF6E6E73), // macOS secondaryLabelColor (Light Aqua)
    error = Color(0xFFFF3B30),           // macOS systemRed (Light Aqua)
    onError = Color(0xFFFFFFFF),
)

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
