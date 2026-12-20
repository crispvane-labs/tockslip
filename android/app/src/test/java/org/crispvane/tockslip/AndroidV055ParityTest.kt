// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip

import org.crispvane.tockslip.core.LineNumberCalculator
import org.crispvane.tockslip.core.MarkdownSyntaxHider
import org.crispvane.tockslip.core.NoteFindReplaceEngine
import org.crispvane.tockslip.core.NoteStatsCounter
import org.crispvane.tockslip.core.NoteTextStats
import org.crispvane.tockslip.core.VaultTagsIndex
import org.crispvane.tockslip.storage.SlipRecord
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AndroidV055ParityTest {

    @Test
    fun noteStatsCounterHandlesEmptySingularPluralAndUnicode() {
        assertEquals(NoteTextStats(0, 0), NoteStatsCounter.counts(""))
        assertEquals("0 words · 0 characters", NoteStatsCounter.formattedStatusText(""))
        assertEquals("1 word · 1 character", NoteStatsCounter.formattedStatusText("A"))
        assertEquals("3 words · 14 characters", NoteStatsCounter.formattedStatusText("one two three!"))
    }

    @Test
    fun lineNumberCalculatorHandlesUnicodeTerminators() {
        assertEquals(1, LineNumberCalculator.lineCount(""))
        assertEquals(3, LineNumberCalculator.lineCount("a\nb\nc"))
        assertEquals(3, LineNumberCalculator.lineCount("a\nb\n"))
        assertEquals(3, LineNumberCalculator.lineCount("a\u2028b\u2029"))
    }

    @Test
    fun findReplaceEngineHandlesCaseWrapAroundAndOverlappingReplaceAll() {
        val text = "Apple apple APPLE"
        assertEquals(3, NoteFindReplaceEngine.matchRanges("apple", text, caseSensitive = false).size)
        assertEquals(1, NoteFindReplaceEngine.matchRanges("apple", text, caseSensitive = true).size)

        val (updated, count) = NoteFindReplaceEngine.replacingAll("a", "aa", "banana", caseSensitive = true)
        assertEquals(3, count)
        assertEquals("baanaanaa", updated)
    }

    @Test
    fun markdownSyntaxHiderPreservesArithmeticCodeHashtagsAndSnakeCase() {
        val sample = """
            # Title
            2 * 3 * 4 and snake_case_name and #hashtag and **bold** and `a * b * c`
            ```sh
            # comment
            ```
        """.trimIndent()
        val analysis = MarkdownSyntaxHider.analyze(sample)
        val hiddenSlices = analysis.hiddenDelimiterRanges.map { sample.substring(it) }
        assertTrue(hiddenSlices.contains("# "))
        assertTrue(hiddenSlices.contains("**"))
        assertTrue(hiddenSlices.contains("`"))

        val mathIdx = sample.indexOf("2 * 3 * 4")
        val mathRange = mathIdx until (mathIdx + "2 * 3 * 4".length)
        assertTrue(analysis.hiddenDelimiterRanges.none { it.first <= mathRange.last && mathRange.first <= it.last })

        val commentIdx = sample.indexOf("# comment")
        val commentRange = commentIdx until (commentIdx + "# comment".length)
        assertTrue(analysis.hiddenDelimiterRanges.none { it.first <= commentRange.last && commentRange.first <= it.last })
    }

    @Test
    fun vaultTagsIndexCollectsAlphabeticallyWithoutHelperSentence() {
        val slips = listOf(
            SlipRecord("1", "a.md", "Note #zebra #Alpha", "", 20261220),
            SlipRecord("2", "b.md", "Note #koha #alpha", "", 20261220),
        )
        val tags = VaultTagsIndex.collectAlphabeticalHashtags(slips)
        assertEquals(listOf("#alpha", "#koha", "#zebra"), tags)
        val rendered = VaultTagsIndex.formattedReadOnlyTagsText(tags)
        assertTrue(rendered.startsWith("# Tags (A–Z)\n\n"))
        assertFalse(rendered.contains("Type any #hashtag below"))
    }
}
