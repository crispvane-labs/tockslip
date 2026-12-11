// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

// Pixel 11 Pro XL OLED-native True Dark & high-contrast Light palettes (WCAG 2.2 AA).
private val TockslipDarkColors = darkColorScheme(
    primary = Color(0xFF93C5FD),
    onPrimary = Color(0xFF0B1120),
    background = Color(0xFF000000),
    onBackground = Color(0xFFE5E7EB),
    surface = Color(0xFF0B0F19),
    onSurface = Color(0xFFF3F4F6),
    surfaceVariant = Color(0xFF1E293B),
    onSurfaceVariant = Color(0xFFCBD5E1),
    error = Color(0xFFF87171),
    onError = Color(0xFF1F0909),
)

private val TockslipLightColors = lightColorScheme(
    primary = Color(0xFF1D4ED8),
    onPrimary = Color(0xFFFFFFFF),
    background = Color(0xFFFFFFFF),
    onBackground = Color(0xFF0F172A),
    surface = Color(0xFFF8FAFC),
    onSurface = Color(0xFF0F172A),
    surfaceVariant = Color(0xFFE2E8F0),
    onSurfaceVariant = Color(0xFF334155),
    error = Color(0xFFB91C1C),
    onError = Color(0xFFFFFFFF),
)

@Composable
fun TockslipTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    content: @Composable () -> Unit,
) {
    MaterialTheme(
        colorScheme = if (darkTheme) TockslipDarkColors else TockslipLightColors,
        content = content,
    )
}
