// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip

import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import org.crispvane.tockslip.storage.SlipRecord
import org.crispvane.tockslip.storage.VaultRepository
import org.crispvane.tockslip.ui.TockslipOfflineHelpCatalog
import org.crispvane.tockslip.ui.enforcePlainTextNoVisualEmoji
import org.crispvane.tockslip.ui.insertPlainTextAtSelection
import org.crispvane.tockslip.ui.sanitizePlainPaste
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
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
    fun enforcePlainTextNoVisualEmoji_keepsAsciiEmoticonsAndCjkWhileStrippingVisualEmoji() {
        val asciiAndCjk = "# Note :) :-D <3 圖書館編目筆記 #koha"
        assertEquals(asciiAndCjk, enforcePlainTextNoVisualEmoji(asciiAndCjk))

        val withVisualEmoji = "Hello \uD83D\uDE80 world \uD83D\uDE00 \u2764\uFE0F \uD83D\uDC4D\uD83C\uDFFD :) 中文"
        assertEquals("Hello  world    :) 中文", enforcePlainTextNoVisualEmoji(withVisualEmoji))
    }

    @Test
    fun decodeUtf8Strictly_flagsInvalidNonUtf8LegacyBytesReadOnly() {
        val (validText, validLegacy) = VaultRepository.decodeUtf8Strictly("Plain UTF-8 筆記".toByteArray())
        assertEquals("Plain UTF-8 筆記", validText)
        assertFalse(validLegacy)

        val invalidBytes = byteArrayOf(0xFF.toByte(), 0xFE.toByte(), 0x41)
        val (_, isLegacy) = VaultRepository.decodeUtf8Strictly(invalidBytes)
        assertTrue(isLegacy)
    }

    @Test
    fun offlineHelpCatalog_containsAllThirteenMacParityOperators() {
        assertEquals(13, TockslipOfflineHelpCatalog.size)
        assertTrue(TockslipOfflineHelpCatalog.all {
            it.category.isNotBlank() && it.syntax.isNotBlank() && it.behavior.isNotBlank() && it.example.isNotBlank()
        })
    }

    @Test
    fun insertPlainTextAtSelection_insertsAtCursorAndStripsVisualEmoji() {
        val initial = TextFieldValue(text = "Hello world", selection = TextRange(5, 5))
        val result = insertPlainTextAtSelection(initial, " plain \uD83D\uDE80 :)")
        assertEquals("Hello plain  :) world", result.text)
        assertEquals(TextRange(15, 15), result.selection)
    }

    @Test
    fun parseTimestampAndSeqComponents_parses12HourTo24HourCorrectly() {
        val parsed = parseTimestampAndSeqComponents("2026_11_Dec_05_03_20_PM_42_initial.md")
        assertNotNull(parsed)
        assertEquals(2026, parsed!!.year)
        assertEquals(12, parsed.month)
        assertEquals(11, parsed.day)
        assertEquals(17, parsed.hour24)
        assertEquals(3, parsed.minute)
        assertEquals(20, parsed.second)
        assertEquals(42L, parsed.sequence)
    }

    @Test
    fun stripExistingConflictSuffix_preventsRecursiveConflictStacking() {
        assertEquals(
            "2026_11_Dec_05_32_24_PM_25_hello-android.md",
            VaultRepository.stripExistingConflictSuffix(
                "2026_11_Dec_05_32_24_PM_25_hello-android_conflict_17_32_57_conflict_17_33_07.md",
            ),
        )
        assertEquals(
            "2026_11_Dec_05_33_21_PM_26_pixel-test-2.md",
            VaultRepository.stripExistingConflictSuffix(
                "2026_11_Dec_05_33_21_PM_26_pixel-test-2_conflict_17_33_28.md",
            ),
        )
    }

    @Test
    fun isStaleSafOwnRead_ignoresOwnEarlierWritesAndDetectsRealExternalEdits() {
        val slip = SlipRecord(
            id = "test-id",
            relativeFilename = "2026_11_Dec_05_32_24_PM_25_hello-android.md",
            content = "Hello Pixel",
            diskSha256 = "hash_v2",
            dateYmdInt = 20261211,
            knownOwnWriteHashes = setOf("hash_v1", "hash_v2"),
            lastLocalWriteMillis = 10_000L,
        )
        // Exact match -> stale/own (no conflict)
        assertTrue(VaultRepository.isStaleSafOwnRead("hash_v2", 11, slip, 15_000L))
        // Stale Google Drive cache returning our own earlier write v1 -> no conflict!
        assertTrue(VaultRepository.isStaleSafOwnRead("hash_v1", 6, slip, 15_000L))
        // Genuine external edit from macOS (never written by this session) -> REAL conflict!
        assertFalse(VaultRepository.isStaleSafOwnRead("hash_from_mac", 20, slip, 15_000L))
    }
}
