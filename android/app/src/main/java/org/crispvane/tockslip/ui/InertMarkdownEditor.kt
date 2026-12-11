// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.ui

import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.EmojiSupportMatch
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.crispvane.tockslip.core.TockslipNativeBridge
import java.nio.charset.StandardCharsets

/**
 * Strictly 2-Primitive Inert Plain-Text Editor:
 * 1. System Monospace Plain Text (`1.6x` line height, zero clickable links, zero Linkify/WebView,
 *    zero conversion of emoji into visual emoticons — `EmojiSupportMatch.None` + input/paste filter).
 * 2. CommonMark ATX Markdown Headers (`# `..`###### `) memoized via Rust `tockslip_extract_atx_headers_json`
 *    for smooth 120 Hz Pixel 11 Pro XL scrolling without redundant JNI calls.
 */
@Composable
fun InertMarkdownEditor(
    value: TextFieldValue,
    onValueChange: (TextFieldValue) -> Unit,
    focusTrigger: Int,
    modifier: Modifier = Modifier,
) {
    val focusRequester = remember { FocusRequester() }
    val scrollState = rememberScrollState()
    val primaryColor = MaterialTheme.colorScheme.primary
    val textColor = MaterialTheme.colorScheme.onBackground

    LaunchedEffect(focusTrigger) {
        runCatching { focusRequester.requestFocus() }
    }

    // Memoize ATX header spans by text identity so 120 Hz scrolling never repeats JNI crossings.
    val cachedHeaders = remember(value.text) {
        if (value.text.isEmpty()) {
            emptyList()
        } else {
            runCatching { TockslipNativeBridge.extractAtxHeaders(value.text) }
                .getOrDefault(emptyList())
        }
    }

    val atxVisualTransformation = remember(primaryColor, value.text, cachedHeaders) {
        VisualTransformation { rawText ->
            val source = rawText.text
            if (source.isEmpty() || cachedHeaders.isEmpty()) {
                return@VisualTransformation TransformedText(rawText, OffsetMapping.Identity)
            }
            val utf8Bytes = source.toByteArray(StandardCharsets.UTF_8)
            val builder = AnnotatedString.Builder(source)
            for (h in cachedHeaders) {
                val startChar = utf8ByteOffsetToCharIndex(utf8Bytes, h.byteStart, source.length)
                val endChar = utf8ByteOffsetToCharIndex(utf8Bytes, h.byteEnd, source.length)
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
            TransformedText(builder.toAnnotatedString(), OffsetMapping.Identity)
        }
    }

    BasicTextField(
        value = value,
        onValueChange = { incoming ->
            val filtered = enforcePlainTextNoVisualEmoji(incoming.text)
            if (filtered == incoming.text) {
                onValueChange(incoming)
            } else {
                val clampedStart = incoming.selection.start.coerceIn(0, filtered.length)
                val clampedEnd = incoming.selection.end.coerceIn(0, filtered.length)
                onValueChange(
                    incoming.copy(
                        text = filtered,
                        selection = TextRange(clampedStart, clampedEnd),
                    ),
                )
            }
        },
        modifier = modifier
            .fillMaxSize()
            .focusRequester(focusRequester)
            .verticalScroll(scrollState)
            .padding(horizontal = 20.dp, vertical = 16.dp),
        textStyle = TextStyle(
            color = textColor,
            fontFamily = FontFamily.Monospace,
            fontSize = 15.5.sp,
            lineHeight = 25.sp,
            platformStyle = PlatformTextStyle(
                emojiSupportMatch = EmojiSupportMatch.None,
            ),
        ),
        keyboardOptions = KeyboardOptions(
            autoCorrectEnabled = false,
            keyboardType = KeyboardType.Text,
        ),
        cursorBrush = SolidColor(primaryColor),
        visualTransformation = atxVisualTransformation,
    )
}

/**
 * Inserts plain UTF-8 text at the active cursor or replaces the active selection,
 * advancing the cursor to the end of the inserted text.
 */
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

/**
 * Plain-Text Clipboard Air-Lock: reads the system clipboard strictly as literal plain UTF-8
 * text (`coerceToText`), stripping rich HTML spans, visual emoji/emoticons, and NUL control bytes.
 */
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

/**
 * Enforces Tockslip's strict plain-text sanctuary: preserves 100% of ASCII (including literal
 * ASCII emoticons like `:)` or `<3`), Latin, punctuation, Markdown, and CJK/Mandarin characters,
 * while stripping visual emoji pictographs and Emoji Presentation Selectors (`U+FE0F`) so no
 * text is ever accepted or converted into visual emoticons.
 */
internal fun enforcePlainTextNoVisualEmoji(raw: String): String {
    if (raw.isEmpty()) return raw
    val sb = StringBuilder(raw.length)
    var i = 0
    while (i < raw.length) {
        val cp = raw.codePointAt(i)
        val charCount = Character.charCount(cp)
        if (!isVisualEmojiOrPresentationControl(cp)) {
            sb.appendCodePoint(cp)
        }
        i += charCount
    }
    return sb.toString()
}

private fun isVisualEmojiOrPresentationControl(cp: Int): Boolean {
    return cp == 0xFE0F || // Emoji Presentation Selector (forces visual color emoticon)
        cp == 0x200D || // Zero-Width Joiner (composite emoji sequences)
        cp == 0x20E3 || // Combining Enclosing Keycap
        cp in 0x1F000..0x1FAFF || // SMP Emoticons, Pictographs, Symbols, Skin-Tone Modifiers, Flags
        cp in 0x2600..0x27BF || // Miscellaneous Symbols & Dingbats rendered as visual emoji
        cp in 0x231A..0x231B || // Watch / Hourglass
        cp in 0x23E9..0x23F3 || // Media/Clock emoji
        cp in 0x23F8..0x23FA || // Media controls emoji
        cp == 0x2B50 || // Star emoji
        cp == 0x2B55 // Heavy large circle emoji
}

private fun utf8ByteOffsetToCharIndex(utf8Bytes: ByteArray, byteOffset: Int, maxChars: Int): Int {
    val clamped = byteOffset.coerceIn(0, utf8Bytes.size)
    val prefix = String(utf8Bytes, 0, clamped, StandardCharsets.UTF_8)
    return prefix.length.coerceIn(0, maxChars)
}
