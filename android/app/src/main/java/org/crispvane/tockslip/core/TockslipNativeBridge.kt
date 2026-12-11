// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.core

import org.json.JSONArray
import java.nio.charset.StandardCharsets

data class AtxHeaderSpan(
    val level: Int,
    val byteStart: Int,
    val byteEnd: Int,
)

/**
 * Thin JNI wrapper around the shared zero-dependency Rust core (`tockslip-core`),
 * compiled as a 16 KB ELF-aligned `libtockslip_jni.so` via NDK r28+.
 *
 * Uses raw UTF-8 `ByteArray` marshalling to avoid Android ART Modified UTF-8 `SIGABRT` crashes
 * on 4-byte Unicode scalars.
 */
object TockslipNativeBridge {
    init {
        System.loadLibrary("tockslip_jni")
    }

    private external fun nativeSanitizeSlugBytes(rawLine1Utf8: ByteArray): ByteArray

    private external fun nativeFormatFilenameBytes(
        year: Int,
        month: Int,
        day: Int,
        hour24: Int,
        minute: Int,
        second: Int,
        sequenceNum: Long,
        rawLine1Utf8: ByteArray,
    ): ByteArray

    private external fun nativeFormatConflictFilenameBytes(
        originalFilenameUtf8: ByteArray,
        hour24: Int,
        minute: Int,
        second: Int,
    ): ByteArray

    private external fun nativeNextSequenceIndexBytes(newlineSeparatedFilenamesUtf8: ByteArray): Long

    private external fun nativeSha256HexBytes(data: ByteArray): ByteArray

    private external fun nativeMatchesQueryBytes(
        queryUtf8: ByteArray,
        relativeFilenameUtf8: ByteArray,
        dateYmdInt: Int,
        bodyUtf8: ByteArray,
    ): Boolean

    private external fun nativeExtractAtxHeadersJsonBytes(markdownUtf8: ByteArray): ByteArray

    fun nativeSanitizeSlug(rawLine1: String): String {
        return String(nativeSanitizeSlugBytes(rawLine1.toByteArray(StandardCharsets.UTF_8)), StandardCharsets.UTF_8)
    }

    fun nativeFormatFilename(
        year: Int,
        month: Int,
        day: Int,
        hour24: Int,
        minute: Int,
        second: Int,
        sequenceNum: Long,
        rawLine1: String,
    ): String {
        val bytes = nativeFormatFilenameBytes(
            year,
            month,
            day,
            hour24,
            minute,
            second,
            sequenceNum,
            rawLine1.toByteArray(StandardCharsets.UTF_8),
        )
        return String(bytes, StandardCharsets.UTF_8)
    }

    fun nativeFormatConflictFilename(
        originalFilename: String,
        hour24: Int,
        minute: Int,
        second: Int,
    ): String {
        val bytes = nativeFormatConflictFilenameBytes(
            originalFilename.toByteArray(StandardCharsets.UTF_8),
            hour24,
            minute,
            second,
        )
        return String(bytes, StandardCharsets.UTF_8)
    }

    fun nativeNextSequenceIndex(newlineSeparatedFilenames: String): Long {
        return nativeNextSequenceIndexBytes(newlineSeparatedFilenames.toByteArray(StandardCharsets.UTF_8))
    }

    fun nativeSha256Hex(data: ByteArray): String {
        return String(nativeSha256HexBytes(data), StandardCharsets.UTF_8)
    }

    fun nativeMatchesQuery(
        query: String,
        relativeFilename: String,
        dateYmdInt: Int,
        bodyUtf8: String,
    ): Boolean {
        return nativeMatchesQueryBytes(
            query.toByteArray(StandardCharsets.UTF_8),
            relativeFilename.toByteArray(StandardCharsets.UTF_8),
            dateYmdInt,
            bodyUtf8.toByteArray(StandardCharsets.UTF_8),
        )
    }

    fun extractAtxHeaders(markdownUtf8: String): List<AtxHeaderSpan> {
        val rawJson = String(
            nativeExtractAtxHeadersJsonBytes(markdownUtf8.toByteArray(StandardCharsets.UTF_8)),
            StandardCharsets.UTF_8,
        )
        if (rawJson.isBlank() || rawJson == "[]") return emptyList()
        val array = JSONArray(rawJson)
        val result = ArrayList<AtxHeaderSpan>(array.length())
        for (i in 0 until array.length()) {
            val obj = array.getJSONObject(i)
            result.add(
                AtxHeaderSpan(
                    level = obj.getInt("level"),
                    byteStart = obj.getInt("byte_start"),
                    byteEnd = obj.getInt("byte_end"),
                ),
            )
        }
        return result
    }
}
