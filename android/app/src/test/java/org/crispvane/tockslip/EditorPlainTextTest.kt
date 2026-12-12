// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip

import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import org.crispvane.tockslip.ui.TockslipEditorKeyboardOptions
import org.crispvane.tockslip.ui.enforcePlainTextNoVisualEmoji
import org.crispvane.tockslip.ui.utf8ByteOffsetsToCharIndices
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import java.nio.charset.StandardCharsets

class EditorPlainTextTest {

    @Test
    fun zwj_preservedInIndicAndPersianText_butStrippedInCompositeEmoji() {
        // Persian "می‌خواهم" uses ZWNJ/ZWJ; Malayalam/Devanagari chillu/conjuncts use U+200D ZWJ
        val devanagariWithZwj = "क्\u200Dष Plain हिंदी"
        assertEquals(devanagariWithZwj, enforcePlainTextNoVisualEmoji(devanagariWithZwj))

        // Composite ZWJ emoji sequence: man technologist (👨 U+1F468 + ZWJ U+200D + 💻 U+1F4BB)
        val compositeEmoji = "Code \uD83D\uDC68\u200D\uD83D\uDCBB clean"
        assertEquals("Code  clean", enforcePlainTextNoVisualEmoji(compositeEmoji))
    }

    @Test
    fun defaultEmojiSquaresAndSubdivisionFlagTags_areStripped() {
        // U+2B1B black large square, U+25FE black medium small square, England flag tag sequence
        val input = "A\u2B1BB\u25FEC\uD83C\uDFF4\uDB40\uDC67\uDB40\uDC62\uDB40\uDC65\uDB40\uDC6E\uDB40\uDC67\uDB40\uDC7FD"
        assertEquals("ABCD", enforcePlainTextNoVisualEmoji(input))
    }

    @Test
    fun cursorSelection_remapsCleanlyWhenEmojiBeforeCursorIsStripped() {
        // "\uD83D\uDE80abc" -> surrogate pair (2 UTF-16 units) + "abc" (cursor after 'b' = index 4)
        val value = TextFieldValue(text = "\uD83D\uDE80abc", selection = TextRange(4, 4))
        val filtered = enforcePlainTextNoVisualEmoji(value)
        assertEquals("abc", filtered.text)
        assertEquals(TextRange(2, 2), filtered.selection)
    }

    @Test
    fun utf8ByteOffsetsToCharIndices_mapsMultiByteAndSurrogatePairsInSingleLinearPass() {
        // "# Café 圖書 𠀀\n## Next" (CJK Extension B U+20000 is 4 UTF-8 bytes and 2 UTF-16 chars)
        val text = "# Café 圖書 \uD840\uDC00\n## Next"
        val line1EndBytes = "# Café 圖書 \uD840\uDC00".toByteArray(StandardCharsets.UTF_8).size
        val line2StartBytes = line1EndBytes + 1
        val totalBytes = text.toByteArray(StandardCharsets.UTF_8).size

        val mapped = utf8ByteOffsetsToCharIndices(
            text,
            intArrayOf(0, line1EndBytes, line2StartBytes, totalBytes),
        )
        assertArrayEquals(
            intArrayOf(0, "# Café 圖書 \uD840\uDC00".length, "# Café 圖書 \uD840\uDC00\n".length, text.length),
            mapped,
        )
    }

    @Test
    fun editorKeyboardOptions_enablesSentenceCaseWithPlainTextAndNoAutoCorrect() {
        assertEquals(KeyboardCapitalization.Sentences, TockslipEditorKeyboardOptions.capitalization)
        assertEquals(false, TockslipEditorKeyboardOptions.autoCorrectEnabled)
        assertEquals(KeyboardType.Text, TockslipEditorKeyboardOptions.keyboardType)
    }
}
