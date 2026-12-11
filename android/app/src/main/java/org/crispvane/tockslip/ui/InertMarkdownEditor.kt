// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.ui

import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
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
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.crispvane.tockslip.core.TockslipNativeBridge
import java.nio.charset.StandardCharsets

/**
 * Strictly 2-Primitive Inert Plain-Text Editor:
 * 1. System Monospace Plain Text (`1.6x` line height, zero clickable links, zero Linkify/WebView).
 * 2. CommonMark ATX Markdown Headers (`# `..`###### `) styled via Rust `tockslip_extract_atx_headers_json`.
 *
 * Opens blank Line 1 (`0` pre-filled `# `) with immediate caret focus.
 */
@Composable
fun InertMarkdownEditor(
    text: String,
    onTextChange: (String) -> Unit,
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

    val atxVisualTransformation = remember(primaryColor) {
        VisualTransformation { rawText ->
            val source = rawText.text
            if (source.isEmpty()) {
                return@VisualTransformation TransformedText(rawText, OffsetMapping.Identity)
            }
            val headers = runCatching { TockslipNativeBridge.extractAtxHeaders(source) }
                .getOrDefault(emptyList())
            if (headers.isEmpty()) {
                return@VisualTransformation TransformedText(rawText, OffsetMapping.Identity)
            }
            val utf8Bytes = source.toByteArray(StandardCharsets.UTF_8)
            val builder = AnnotatedString.Builder(source)
            for (h in headers) {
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
        value = text,
        onValueChange = onTextChange,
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
        ),
        cursorBrush = SolidColor(primaryColor),
        visualTransformation = atxVisualTransformation,
    )
}

/**
 * Plain-Text Clipboard Air-Lock: reads the system clipboard strictly as literal plain UTF-8
 * text (`coerceToText`), stripping rich HTML spans, inline images, and NUL control bytes.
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
    // Strip NUL bytes and normalize CRLF/CR to LF for deterministic cross-OS Markdown.
    return raw
        .replace("\u0000", "")
        .replace("\r\n", "\n")
        .replace("\r", "\n")
}

private fun utf8ByteOffsetToCharIndex(utf8Bytes: ByteArray, byteOffset: Int, maxChars: Int): Int {
    val clamped = byteOffset.coerceIn(0, utf8Bytes.size)
    val prefix = String(utf8Bytes, 0, clamped, StandardCharsets.UTF_8)
    return prefix.length.coerceIn(0, maxChars)
}
