// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip

import org.crispvane.tockslip.storage.VaultRepository
import org.crispvane.tockslip.ui.TockslipOfflineHelpCatalog
import org.crispvane.tockslip.ui.sanitizePlainPaste
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TockslipParityUnitTest {

    @Test
    fun parseDateYmdFromFilename_parsesValidTockslipTimestamp() {
        assertEquals(
            20261211,
            VaultRepository.parseDateYmdFromFilename("2026_11_Dec_03_20_10_PM_1_pixel-notes.md"),
        )
        assertEquals(
            20261211,
            VaultRepository.parseDateYmdFromFilename("sub/folder/2026_11_Dec_03_20_10_PM_1_nested.md"),
        )
        assertEquals(
            20260105,
            VaultRepository.parseDateYmdFromFilename("2026_05_Jan_09_00_00_AM_42.md"),
        )
    }

    @Test
    fun countLiteralOccurrences_countsCaseInsensitiveNonOverlappingMatches() {
        assertEquals(3, countLiteralOccurrences("Koha koha KOHA alma", "koha"))
        assertEquals(0, countLiteralOccurrences("hello", ""))
    }

    @Test
    fun parseDateYmdFromFilename_returnsZeroForLegacyOrInvalidNames() {
        assertEquals(0, VaultRepository.parseDateYmdFromFilename("legacy-note.md"))
        assertEquals(0, VaultRepository.parseDateYmdFromFilename("2026_99_Dec_00_00_00_AM_1.md"))
        assertEquals(0, VaultRepository.parseDateYmdFromFilename("2026_11_Foo_00_00_00_AM_1.md"))
    }

    @Test
    fun sanitizePlainPaste_stripsNulAndNormalizesLineEndings() {
        val raw = "Line 1\r\nLine 2\rLine 3\u0000 中文筆記"
        assertEquals("Line 1\nLine 2\nLine 3 中文筆記", sanitizePlainPaste(raw))
    }

    @Test
    fun offlineHelpCatalog_containsAllThirteenMacParityOperators() {
        assertEquals(13, TockslipOfflineHelpCatalog.size)
        assertTrue(TockslipOfflineHelpCatalog.all {
            it.category.isNotBlank() && it.syntax.isNotBlank() && it.behavior.isNotBlank() && it.example.isNotBlank()
        })
    }
}
