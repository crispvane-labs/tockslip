// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import org.crispvane.tockslip.session.parseTimestampAndSeqComponents
import org.crispvane.tockslip.storage.PreWriteAction
import org.crispvane.tockslip.storage.SlipRecord
import org.crispvane.tockslip.storage.VaultRepository
import org.crispvane.tockslip.ui.TockslipMacDarkColors
import org.crispvane.tockslip.ui.TockslipMacLightColors
import org.crispvane.tockslip.ui.TockslipOfflineHelpCatalog
import org.crispvane.tockslip.ui.enforcePlainTextNoVisualEmoji
import org.crispvane.tockslip.ui.insertPlainTextAtSelection
import org.crispvane.tockslip.ui.sanitizePlainPaste
import org.crispvane.tockslip.ui.tockslipNewNoteButtonColor
import org.crispvane.tockslip.widget.formatSlipWidgetSnippet
import org.crispvane.tockslip.widget.formatSlipWidgetTitle
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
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
    fun parseDateYmdFromFilename_returnsZeroForLegacyOrInvalidNames() {
        assertEquals(0, VaultRepository.parseDateYmdFromFilename("legacy-note.md"))
        assertEquals(0, VaultRepository.parseDateYmdFromFilename("2026_99_Dec_00_00_00_AM_1.md"))
        assertEquals(0, VaultRepository.parseDateYmdFromFilename("2026_11_Foo_00_00_00_AM_1.md"))
    }

    @Test
    fun countLiteralOccurrences_countsCaseInsensitiveNonOverlappingMatches() {
        assertEquals(3, countLiteralOccurrences("Koha koha KOHA alma", "koha"))
        assertEquals(0, countLiteralOccurrences("hello", ""))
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
        assertTrue(
            TockslipOfflineHelpCatalog.all {
                it.category.isNotBlank() && it.syntax.isNotBlank() && it.behavior.isNotBlank() && it.example.isNotBlank()
            },
        )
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
    }

    @Test
    fun isStaleSafOwnRead_AndAppendOwnHashCap() {
        val slip = sampleSlip(safUriString = "content://drive/doc/25")
        assertTrue(VaultRepository.isStaleSafOwnRead("hash_v2", 11, slip, 15_000L))
        assertTrue(VaultRepository.isStaleSafOwnRead("hash_v1", 6, slip, 15_000L))
        // 0-byte settle stream within 30 s window on SAF -> treated as settling own read
        assertTrue(VaultRepository.isStaleSafOwnRead("empty_hash", 0, slip, 25_000L))
        // Real external edit from macOS -> NOT stale!
        assertFalse(VaultRepository.isStaleSafOwnRead("hash_from_mac", 20, slip, 15_000L))
        // Outside 30 s settle window, an earlier historical hash_v1 reverted on macOS is NOT stale!
        assertFalse(VaultRepository.isStaleSafOwnRead("hash_v1", 6, slip, 50_000L))

        var hashes: Set<String> = emptySet()
        for (i in 1..80) {
            hashes = VaultRepository.appendOwnHash(hashes, "h$i")
        }
        assertEquals(VaultRepository.MAX_OWN_WRITE_HASHES, hashes.size)
        assertFalse("h1" in hashes)
        assertTrue("h80" in hashes)
    }

    @Test
    fun decidePreWrite_neverResurrectsExternallyDeletedSlipsOutsideSettleWindow() {
        val localSlip = sampleSlip(safUriString = null)
        // Missing backing file + clean buffer -> DropCleanExternallyDeleted
        assertEquals(
            PreWriteAction.DropCleanExternallyDeleted,
            VaultRepository.decidePreWrite(
                backingPresent = false,
                diskHash = null,
                diskByteCount = 0,
                slip = localSlip,
                nowMillis = 60_000L,
                newBodyEqualsSaved = true,
                newBodyEmpty = false,
            ),
        )
        // Missing backing file + dirty buffer -> PreserveDirtyBufferAsNewFile
        assertEquals(
            PreWriteAction.PreserveDirtyBufferAsNewFile,
            VaultRepository.decidePreWrite(
                backingPresent = false,
                diskHash = null,
                diskByteCount = 0,
                slip = localSlip,
                nowMillis = 60_000L,
                newBodyEqualsSaved = false,
                newBodyEmpty = false,
            ),
        )
        // SAF document within 30 s settle window -> OverwriteInPlace (not mistaken for external delete!)
        val settlingSafSlip = sampleSlip(safUriString = "content://drive/doc/25")
        assertEquals(
            PreWriteAction.OverwriteInPlace,
            VaultRepository.decidePreWrite(
                backingPresent = false,
                diskHash = null,
                diskByteCount = 0,
                slip = settlingSafSlip,
                nowMillis = 20_000L,
                newBodyEqualsSaved = false,
                newBodyEmpty = false,
            ),
        )
    }

    @Test
    fun safListedPayloadAndUsableTreeUri_validateCorrectly() {
        assertNull(VaultRepository.safListedPayloadOrNull(null))
        assertEquals(0, VaultRepository.safListedPayloadOrNull(byteArrayOf())!!.size)

        assertFalse(VaultRepository.isUsableSafTreeUri(null))
        assertFalse(VaultRepository.isUsableSafTreeUri(""))
        assertFalse(VaultRepository.isUsableSafTreeUri("file:///tmp/vault"))
        assertFalse(VaultRepository.isUsableSafTreeUri("garbage"))
        assertTrue(VaultRepository.isUsableSafTreeUri("content://com.android.externalstorage.documents/tree/primary%3ANotes"))
    }

    @Test
    fun macosThemes_useHighContrastMonochromeBlackWhiteMacOsColorSchemes() {
        // Dark Mode uses pure black (#000000) surfaces with pure white (#FFFFFF) text, accents, and outlines
        assertEquals(Color(0xFF000000), TockslipMacDarkColors.background)
        assertEquals(Color(0xFF000000), TockslipMacDarkColors.surface)
        assertEquals(Color(0xFFFFFFFF), TockslipMacDarkColors.primary)
        assertEquals(Color(0xFF000000), TockslipMacDarkColors.onPrimary)
        assertEquals(Color(0xFFFFFFFF), TockslipMacDarkColors.onBackground)
        assertEquals(Color(0xFFFFFFFF), TockslipMacDarkColors.outline)
        assertEquals(Color(0xFFFFFFFF), TockslipMacDarkColors.error)
        assertEquals(Color(0xFF000000), TockslipMacDarkColors.onError)

        // Light Mode uses pure white (#FFFFFF) surfaces with pure black (#000000) text, accents, and outlines
        assertEquals(Color(0xFFFFFFFF), TockslipMacLightColors.background)
        assertEquals(Color(0xFFFFFFFF), TockslipMacLightColors.surface)
        assertEquals(Color(0xFF000000), TockslipMacLightColors.primary)
        assertEquals(Color(0xFFFFFFFF), TockslipMacLightColors.onPrimary)
        assertEquals(Color(0xFF000000), TockslipMacLightColors.onBackground)
        assertEquals(Color(0xFF000000), TockslipMacLightColors.outline)
        assertEquals(Color(0xFF000000), TockslipMacLightColors.error)
        assertEquals(Color(0xFFFFFFFF), TockslipMacLightColors.onError)

        // Create New Note (+) button is the sole blue element: macOS systemBlue in Dark (#0A84FF) and Light (#007AFF)
        assertEquals(Color(0xFF0A84FF), tockslipNewNoteButtonColor(darkTheme = true))
        assertEquals(Color(0xFF007AFF), tockslipNewNoteButtonColor(darkTheme = false))
    }

    @Test
    fun widgetFormatters_extractLine1TitleAndBoundedPlainSnippet() {
        val slip = SlipRecord(
            id = "s1",
            relativeFilename = "2026_12_Dec_01_00_00_PM_1_checklist.md",
            content = "\n# Daily Checklist\n- Item A\n- Item B\n- Item C",
            diskSha256 = "h1",
            dateYmdInt = 20261212,
        )
        assertEquals("# Daily Checklist", formatSlipWidgetTitle(slip))
        assertEquals("# Daily Checklist\n- Item A\n- Item B", formatSlipWidgetSnippet(slip, maxLines = 3))

        val blankSlip = slip.copy(content = "   \n  ")
        assertEquals("2026_12_Dec_01_00_00_PM_1_checklist.md", formatSlipWidgetTitle(blankSlip))
    }

    private fun sampleSlip(safUriString: String?): SlipRecord {
        return SlipRecord(
            id = "test-id",
            relativeFilename = "2026_11_Dec_05_32_24_PM_25_hello-android.md",
            content = "Hello Pixel",
            diskSha256 = "hash_v2",
            dateYmdInt = 20261211,
            safUriString = safUriString,
            knownOwnWriteHashes = setOf("hash_v1", "hash_v2"),
            lastLocalWriteMillis = 10_000L,
        )
    }
}
