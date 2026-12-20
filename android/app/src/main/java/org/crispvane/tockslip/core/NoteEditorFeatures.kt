// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.core

import org.crispvane.tockslip.storage.SlipRecord
import java.text.BreakIterator
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

data class NoteTextStats(
    val words: Int,
    val characters: Int,
)

/** Unicode-safe live word and character counter matching Tockslip macOS v0.5.5. */
object NoteStatsCounter {
    fun counts(text: String): NoteTextStats {
        if (text.isEmpty()) return NoteTextStats(0, 0)
        val iter = BreakIterator.getWordInstance(Locale.ROOT)
        iter.setText(text)
        var words = 0
        var start = iter.first()
        var end = iter.next()
        while (end != BreakIterator.DONE) {
            var hasWordChar = false
            for (i in start until end) {
                if (Character.isLetterOrDigit(text[i])) {
                    hasWordChar = true
                    break
                }
            }
            if (hasWordChar) words += 1
            start = end
            end = iter.next()
        }
        return NoteTextStats(words = words, characters = text.length)
    }

    fun formattedStatusText(text: String): String {
        val stats = counts(text)
        val wordUnit = if (stats.words == 1) "word" else "words"
        val charUnit = if (stats.characters == 1) "character" else "characters"
        return "${stats.words} $wordUnit · ${stats.characters} $charUnit"
    }
}

/** Pure 1-based logical line counter matching macOS LineNumberCalculator (including Unicode terminators). */
object LineNumberCalculator {
    fun lineCount(text: String): Int {
        if (text.isEmpty()) return 1
        var lines = 1
        var i = 0
        while (i < text.length) {
            val ch = text[i]
            if (ch == '\r') {
                if (i + 1 < text.length && text[i + 1] == '\n') i += 1
                lines += 1
            } else if (ch == '\n' || ch == '\u0085' || ch == '\u2028' || ch == '\u2029') {
                lines += 1
            }
            i += 1
        }
        return lines
    }
}

/** Deterministic non-overlapping Find & Replace engine matching Tockslip macOS v0.5.5. */
object NoteFindReplaceEngine {
    fun matchRanges(query: String, text: String, caseSensitive: Boolean = false): List<IntRange> {
        if (query.isEmpty() || text.isEmpty()) return emptyList()
        val matches = mutableListOf<IntRange>()
        var idx = 0
        while (idx <= text.length - query.length) {
            val found = text.indexOf(query, startIndex = idx, ignoreCase = !caseSensitive)
            if (found < 0) break
            matches.add(found until (found + query.length))
            idx = found + query.length
        }
        return matches
    }

    fun nextMatchIndex(ranges: List<IntRange>, afterOffset: Int): Int? {
        if (ranges.isEmpty()) return null
        val found = ranges.indexOfFirst { it.first >= afterOffset }
        return if (found >= 0) found else 0
    }

    fun previousMatchIndex(ranges: List<IntRange>, beforeOffset: Int): Int? {
        if (ranges.isEmpty()) return null
        val found = ranges.indexOfLast { it.first < beforeOffset }
        return if (found >= 0) found else ranges.lastIndex
    }

    fun replacingAll(
        query: String,
        replacement: String,
        text: String,
        caseSensitive: Boolean = false,
    ): Pair<String, Int> {
        val ranges = matchRanges(query, text, caseSensitive)
        if (ranges.isEmpty()) return text to 0
        val sb = StringBuilder(text.length)
        var cursor = 0
        for (r in ranges) {
            sb.append(text, cursor, r.first)
            sb.append(replacement)
            cursor = r.last + 1
        }
        sb.append(text, cursor, text.length)
        return sb.toString() to ranges.size
    }
}

/**
 * Non-destructive Markdown syntax delimiter analyzer matching macOS v0.5.5:
 * preserves arithmetic (`2 * 3 * 4`), `#hashtags`, `snake_case`, inline code, and fenced code blocks.
 */
object MarkdownSyntaxHider {
    data class Analysis(
        val hiddenDelimiterRanges: List<IntRange>,
        val boldRanges: List<IntRange>,
        val italicRanges: List<IntRange>,
        val strikeRanges: List<IntRange>,
    )

    private val atxHeaderPrefix = Regex("(?m)^(#{1,6}[ \\t]+)")
    private val blockquotePrefix = Regex("(?m)^(>[ \\t]?)")
    private val boldAsterisk = Regex("""(\*\*)(?=\S)([^\*\n]+?)(?<=\S)(\*\*)""")
    private val boldUnderscore = Regex("""(?<![\p{L}\p{N}_])(__)(?=\S)([^_\n]+?)(?<=\S)(__)(?![\p{L}\p{N}_])""")
    private val italicAsterisk = Regex("""(?<![\*\\])(\*)(?=[^\s\*])([^\*\n]+?)(?<=[^\s\*])(\*)(?!\*)""")
    private val italicUnderscore = Regex("""(?<![\p{L}\p{N}_])(_)(?=[^\s_])([^_\n]+?)(?<=[^\s_])(_)(?![\p{L}\p{N}_])""")
    private val strikethrough = Regex("""(~~)(?=\S)([^~\n]+?)(?<=\S)(~~)""")
    private val inlineCode = Regex("""(`)([^`\n]+?)(`)""")
    private val markdownLink = Regex("""(\[)([^\[\]\n]+)(\]\([^\)\n]+\))""")

    private fun fencedCodeBlockRanges(text: String): List<IntRange> {
        val ranges = mutableListOf<IntRange>()
        var lineStart = 0
        var openStart: Int? = null
        var openMarker = '\u0000'
        var openRun = 0
        while (lineStart < text.length) {
            val nl = text.indexOf('\n', lineStart)
            val lineEnd = if (nl >= 0) nl + 1 else text.length
            var cursor = lineStart
            var indent = 0
            while (cursor < lineEnd && text[cursor] == ' ' && indent < 3) {
                cursor += 1
                indent += 1
            }
            var run = 0
            var marker = '\u0000'
            if (cursor < lineEnd && (text[cursor] == '`' || text[cursor] == '~')) {
                marker = text[cursor]
                while (cursor < lineEnd && text[cursor] == marker) {
                    cursor += 1
                    run += 1
                }
            }
            if (run >= 3) {
                if (openStart != null) {
                    if (marker == openMarker && run >= openRun) {
                        ranges.add(openStart until lineEnd)
                        openStart = null
                    }
                } else {
                    openStart = lineStart
                    openMarker = marker
                    openRun = run
                }
            }
            lineStart = lineEnd
        }
        if (openStart != null) {
            ranges.add(openStart until text.length)
        }
        return ranges
    }

    private fun overlaps(range: IntRange, protected: List<IntRange>): Boolean =
        protected.any { it.first <= range.last && range.first <= it.last }

    fun analyze(text: String): Analysis {
        if (text.isEmpty()) return Analysis(emptyList(), emptyList(), emptyList(), emptyList())
        val fenced = fencedCodeBlockRanges(text)
        val inlineMatches = inlineCode.findAll(text).filter { !overlaps(it.range, fenced) }.toList()
        val protected = fenced + inlineMatches.map { it.range }

        val hidden = mutableListOf<IntRange>()
        val bold = mutableListOf<IntRange>()
        val italic = mutableListOf<IntRange>()
        val strike = mutableListOf<IntRange>()

        atxHeaderPrefix.findAll(text).filter { !overlaps(it.range, fenced) }.forEach { m ->
            m.groups[1]?.range?.let(hidden::add)
        }
        blockquotePrefix.findAll(text).filter { !overlaps(it.range, fenced) }.forEach { m ->
            m.groups[1]?.range?.let(hidden::add)
        }
        boldAsterisk.findAll(text).filter { !overlaps(it.range, protected) }.forEach { m ->
            m.groups[1]?.range?.let(hidden::add)
            m.groups[2]?.range?.let(bold::add)
            m.groups[3]?.range?.let(hidden::add)
        }
        boldUnderscore.findAll(text).filter { !overlaps(it.range, protected) }.forEach { m ->
            m.groups[1]?.range?.let(hidden::add)
            m.groups[2]?.range?.let(bold::add)
            m.groups[3]?.range?.let(hidden::add)
        }
        italicAsterisk.findAll(text).filter { !overlaps(it.range, protected) }.forEach { m ->
            m.groups[1]?.range?.let(hidden::add)
            m.groups[2]?.range?.let(italic::add)
            m.groups[3]?.range?.let(hidden::add)
        }
        italicUnderscore.findAll(text).filter { !overlaps(it.range, protected) }.forEach { m ->
            m.groups[1]?.range?.let(hidden::add)
            m.groups[2]?.range?.let(italic::add)
            m.groups[3]?.range?.let(hidden::add)
        }
        strikethrough.findAll(text).filter { !overlaps(it.range, protected) }.forEach { m ->
            m.groups[1]?.range?.let(hidden::add)
            m.groups[2]?.range?.let(strike::add)
            m.groups[3]?.range?.let(hidden::add)
        }
        inlineMatches.forEach { m ->
            m.groups[1]?.range?.let(hidden::add)
            m.groups[3]?.range?.let(hidden::add)
        }
        markdownLink.findAll(text).filter { !overlaps(it.range, protected) }.forEach { m ->
            m.groups[1]?.range?.let(hidden::add)
            m.groups[3]?.range?.let(hidden::add)
        }

        return Analysis(hidden, bold, italic, strike)
    }
}

/** Collects and formats an alphabetical read-only index of `#hashtags` across all vault notes. */
object VaultTagsIndex {
    private val tagRegex = Regex("""(?<![\p{L}\p{N}_/])#([A-Za-z0-9][A-Za-z0-9_/-]*)""")

    fun collectAlphabeticalHashtags(slips: List<SlipRecord>): List<String> {
        val unique = mutableSetOf<String>()
        for (slip in slips) {
            for (match in tagRegex.findAll(slip.content)) {
                val raw = match.groupValues[1].lowercase(Locale.ROOT)
                if (raw.isNotEmpty()) unique.add("#$raw")
            }
        }
        return unique.sortedWith(String.CASE_INSENSITIVE_ORDER)
    }

    fun formattedReadOnlyTagsText(hashtags: List<String>): String = buildString {
        append("# Tags (A–Z)\n\n")
        if (hashtags.isEmpty()) {
            append("No #hashtags found in your Tockslip Markdown notes folder yet.")
        } else {
            append(hashtags.joinToString("\n"))
        }
    }

    fun defaultExportFilename(date: Date = Date()): String {
        val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        return "Tockslip_Tags_${fmt.format(date)}.md"
    }
}
