// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.ui

import android.content.ClipboardManager
import android.content.Context
import android.view.inputmethod.InputMethodManager
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.EmojiSupportMatch
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.crispvane.tockslip.core.LineNumberCalculator
import org.crispvane.tockslip.core.MarkdownSyntaxHider
import org.crispvane.tockslip.core.TockslipNativeBridge

internal val TockslipEditorKeyboardOptions = KeyboardOptions(
    capitalization = KeyboardCapitalization.Sentences,
    autoCorrectEnabled = false,
    keyboardType = KeyboardType.Text,
)

/**
 * Strictly 2-Primitive Inert Plain-Text Editor (`v0.2.0`):
 * 1. System Monospace Plain Text (`1.6x` line height, zero clickable links, zero Linkify/WebView,
 *    zero conversion of emoji into visual emoticons — `EmojiSupportMatch.None` + input/paste filter).
 * 2. CommonMark ATX Markdown Headers (`# `..`###### `) memoized via Rust `tockslip_extract_atx_headers_json`
 *    with single-pass O(N) UTF-8 byte -> UTF-16 char offset mapping for 120 Hz Pixel 11 Pro XL scrolling.
 */
@Composable
fun InertMarkdownEditor(
    value: TextFieldValue,
    onValueChange: (TextFieldValue) -> Unit,
    focusTrigger: Int,
    modifier: Modifier = Modifier,
    readOnly: Boolean = false,
    showLineNumbers: Boolean = false,
    hideMarkdownSyntax: Boolean = false,
) {
    val focusRequester = remember { FocusRequester() }
    val scrollState = rememberScrollState()
    val view = LocalView.current
    val primaryColor = MaterialTheme.colorScheme.primary
    val textColor = MaterialTheme.colorScheme.onBackground
    val bgColor = MaterialTheme.colorScheme.background
    val outlineColor = MaterialTheme.colorScheme.outline

    LaunchedEffect(focusTrigger) {
        runCatching { focusRequester.requestFocus() }
        if (focusTrigger > 0) {
            runCatching {
                val imm = view.context.getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager
                imm?.restartInput(view)
            }
        }
    }

    val cachedHeaders = remember(value.text) {
        if (value.text.isEmpty()) {
            emptyList()
        } else {
            runCatching { TockslipNativeBridge.extractAtxHeaders(value.text) }
                .getOrDefault(emptyList())
        }
    }

    val syntaxAnalysis = remember(value.text, hideMarkdownSyntax) {
        if (hideMarkdownSyntax && value.text.isNotEmpty()) {
            MarkdownSyntaxHider.analyze(value.text)
        } else {
            null
        }
    }

    val atxVisualTransformation = remember(primaryColor, value.text, cachedHeaders, syntaxAnalysis) {
        VisualTransformation { rawText ->
            val source = rawText.text
            if (source.isEmpty() || (cachedHeaders.isEmpty() && syntaxAnalysis == null)) {
                return@VisualTransformation TransformedText(rawText, OffsetMapping.Identity)
            }
            val builder = AnnotatedString.Builder(source)
            if (cachedHeaders.isNotEmpty()) {
                val byteOffsets = IntArray(cachedHeaders.size * 2)
                cachedHeaders.forEachIndexed { index, h ->
                    byteOffsets[index * 2] = h.byteStart
                    byteOffsets[index * 2 + 1] = h.byteEnd
                }
                val charIndices = utf8ByteOffsetsToCharIndices(source, byteOffsets)
                cachedHeaders.forEachIndexed { index, h ->
                    val startChar = charIndices[index * 2]
                    val endChar = charIndices[index * 2 + 1]
                    if (startChar < endChar && endChar <= source.length) {
                        val sizeSp = when (h.level) {
                            1 -> 22.sp
                            2 -> 19.sp
                            3 -> 17.sp
                            else -> 16.sp
                        }
                        builder.addStyle(
                            SpanStyle(
                                color = primaryColor,
                                fontWeight = FontWeight.Bold,
                                fontSize = sizeSp,
                            ),
                            start = startChar,
                            end = endChar,
                        )
                    }
                }
            }
            if (syntaxAnalysis != null) {
                for (r in syntaxAnalysis.boldRanges) {
                    if (r.first <= r.last && r.last + 1 <= source.length) {
                        builder.addStyle(SpanStyle(fontWeight = FontWeight.Bold), r.first, r.last + 1)
                    }
                }
                for (r in syntaxAnalysis.italicRanges) {
                    if (r.first <= r.last && r.last + 1 <= source.length) {
                        builder.addStyle(SpanStyle(fontStyle = FontStyle.Italic), r.first, r.last + 1)
                    }
                }
                for (r in syntaxAnalysis.strikeRanges) {
                    if (r.first <= r.last && r.last + 1 <= source.length) {
                        builder.addStyle(SpanStyle(textDecoration = TextDecoration.LineThrough), r.first, r.last + 1)
                    }
                }
                for (r in syntaxAnalysis.hiddenDelimiterRanges) {
                    if (r.first <= r.last && r.last + 1 <= source.length) {
                        builder.addStyle(
                            SpanStyle(color = Color.Transparent, fontSize = 0.01.sp),
                            r.first,
                            r.last + 1,
                        )
                    }
                }
            }
            TransformedText(builder.toAnnotatedString(), OffsetMapping.Identity)
        }
    }

    val totalLines = remember(value.text, showLineNumbers) {
        if (showLineNumbers) LineNumberCalculator.lineCount(value.text) else 0
    }

    Row(
        modifier = modifier
            .fillMaxSize()
            .background(bgColor),
    ) {
        if (showLineNumbers) {
            Column(
                modifier = Modifier
                    .fillMaxHeight()
                    .verticalScroll(scrollState)
                    .background(bgColor)
                    .padding(start = 8.dp, end = 8.dp, top = 16.dp, bottom = 16.dp)
                    .widthIn(min = 28.dp),
                horizontalAlignment = Alignment.End,
            ) {
                val gutterText = remember(totalLines) {
                    (1..totalLines).joinToString("\n")
                }
                Text(
                    text = gutterText,
                    color = textColor,
                    fontFamily = FontFamily.Monospace,
                    fontSize = 13.5.sp,
                    lineHeight = 25.sp,
                    textAlign = TextAlign.End,
                )
            }
            VerticalDivider(thickness = 1.dp, color = outlineColor)
        }
        BasicTextField(
            value = value,
            onValueChange = { incoming -> onValueChange(enforcePlainTextNoVisualEmoji(incoming)) },
            readOnly = readOnly,
            modifier = Modifier
                .weight(1f)
                .fillMaxHeight()
                .focusRequester(focusRequester)
                .verticalScroll(scrollState)
                .padding(horizontal = if (showLineNumbers) 14.dp else 20.dp, vertical = 16.dp),
            textStyle = TextStyle(
                color = textColor,
                fontFamily = FontFamily.Monospace,
                fontSize = 15.5.sp,
                lineHeight = 25.sp,
                platformStyle = PlatformTextStyle(
                    emojiSupportMatch = EmojiSupportMatch.None,
                ),
            ),
            keyboardOptions = TockslipEditorKeyboardOptions,
            cursorBrush = SolidColor(primaryColor),
            visualTransformation = atxVisualTransformation,
        )
    }
}

internal fun insertPlainTextAtSelection(current: TextFieldValue, plainText: String): TextFieldValue {
    val clean = sanitizePlainPaste(plainText)
    val start = current.selection.min.coerceIn(0, current.text.length)
    val end = current.selection.max.coerceIn(start, current.text.length)
    val updated = buildString(current.text.length - (end - start) + clean.length) {
        append(current.text, 0, start)
        append(clean)
        append(current.text, end, current.text.length)
    }
    val newCursor = start + clean.length
    return TextFieldValue(text = updated, selection = TextRange(newCursor, newCursor))
}

fun readClipboardAsPlainUtf8(context: Context): String? {
    val manager = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        ?: return null
    val clip = manager.primaryClip ?: return null
    if (clip.itemCount == 0) return null
    val plain = clip.getItemAt(0).coerceToText(context)?.toString() ?: return null
    return sanitizePlainPaste(plain)
}

internal fun sanitizePlainPaste(raw: String): String {
    val normalized = raw
        .replace("\u0000", "")
        .replace("\r\n", "\n")
        .replace("\r", "\n")
    return enforcePlainTextNoVisualEmoji(normalized)
}

internal fun enforcePlainTextNoVisualEmoji(raw: String): String {
    return stripVisualEmoji(raw, keptBefore = null)
}

/** Cursor-preserving plain-text filter: remaps selection offsets across any stripped visual emoji. */
internal fun enforcePlainTextNoVisualEmoji(value: TextFieldValue): TextFieldValue {
    val raw = value.text
    val keptBefore = IntArray(raw.length + 1)
    val filtered = stripVisualEmoji(raw, keptBefore)
    if (filtered.length == raw.length) return value
    fun mapIndex(index: Int): Int = keptBefore[index.coerceIn(0, raw.length)]
    return TextFieldValue(
        text = filtered,
        selection = TextRange(mapIndex(value.selection.start), mapIndex(value.selection.end)),
    )
}

private fun stripVisualEmoji(raw: String, keptBefore: IntArray?): String {
    if (raw.isEmpty()) return raw
    val sb = StringBuilder(raw.length)
    var i = 0
    var previousWasStripped = false
    while (i < raw.length) {
        val cp = raw.codePointAt(i)
        val charCount = Character.charCount(cp)
        val strip = if (cp == ZERO_WIDTH_JOINER) {
            // Strip ZWJ only when adjacent to a stripped visual emoji; preserve Indic/Persian joiners.
            val next = i + charCount
            previousWasStripped || (next < raw.length && isVisualEmojiOrPresentationControl(raw.codePointAt(next)))
        } else {
            isVisualEmojiOrPresentationControl(cp)
        }
        if (keptBefore != null) {
            for (k in 0 until charCount) keptBefore[i + k] = sb.length
        }
        if (!strip) sb.appendCodePoint(cp)
        previousWasStripped = strip
        i += charCount
    }
    if (keptBefore != null) keptBefore[raw.length] = sb.length
    return sb.toString()
}

private const val ZERO_WIDTH_JOINER = 0x200D

private fun isVisualEmojiOrPresentationControl(cp: Int): Boolean {
    return cp == 0xFE0F || // Emoji Presentation Selector
        cp == 0x20E3 || // Combining Enclosing Keycap
        cp in 0x1F000..0x1FAFF || // SMP Emoticons, Pictographs, Symbols, Skin-Tone Modifiers, Flags
        cp in 0xE0020..0xE007F || // Subdivision-flag tag characters
        cp in 0x2600..0x27BF || // Miscellaneous Symbols & Dingbats
        cp in 0x231A..0x231B || // Watch / Hourglass
        cp in 0x23E9..0x23F3 || // Media/Clock emoji
        cp in 0x23F8..0x23FA || // Media controls emoji
        cp in 0x25FD..0x25FE || // Default-emoji medium-small squares
        cp in 0x2B1B..0x2B1C || // Default-emoji large squares
        cp == 0x2B50 || // Star emoji
        cp == 0x2B55 // Heavy large circle emoji
}

/** Single-pass O(N) mapping of UTF-8 byte offsets in [text] to UTF-16 char indices. */
internal fun utf8ByteOffsetsToCharIndices(text: String, byteOffsets: IntArray): IntArray {
    val order = byteOffsets.indices.sortedBy { byteOffsets[it] }
    val result = IntArray(byteOffsets.size)
    var next = 0
    var bytePos = 0
    var i = 0
    while (i < text.length && next < order.size) {
        val cp = text.codePointAt(i)
        val width = when {
            cp < 0x80 -> 1
            cp < 0x800 -> 2
            cp < 0x10000 -> 3
            else -> 4
        }
        while (next < order.size && byteOffsets[order[next]] < bytePos + width) {
            result[order[next]] = i
            next += 1
        }
        bytePos += width
        i += Character.charCount(cp)
    }
    while (next < order.size) {
        result[order[next]] = text.length
        next += 1
    }
    return result
}
