// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.core

import org.json.JSONArray

data class AtxHeaderSpan(
    val level: Int,
    val byteStart: Int,
    val byteEnd: Int,
)

/**
 * Thin JNI wrapper around the shared zero-dependency Rust core (`tockslip-core`),
 * compiled as a 16 KB ELF-aligned `libtockslip_jni.so` via NDK r28+.
 */
object TockslipNativeBridge {
    init {
        System.loadLibrary("tockslip_jni")
    }

    external fun nativeSanitizeSlug(rawLine1: String): String

    external fun nativeFormatFilename(
        year: Int,
        month: Int,
        day: Int,
        hour24: Int,
        minute: Int,
        second: Int,
        sequenceNum: Long,
        rawLine1: String,
    ): String

    external fun nativeFormatConflictFilename(
        originalFilename: String,
        hour24: Int,
        minute: Int,
        second: Int,
    ): String

    external fun nativeNextSequenceIndex(newlineSeparatedFilenames: String): Long

    external fun nativeSha256Hex(data: ByteArray): String

    external fun nativeMatchesQuery(
        query: String,
        relativeFilename: String,
        dateYmdInt: Int,
        bodyUtf8: String,
    ): Boolean

    external fun nativeExtractAtxHeadersJson(markdownUtf8: String): String

    fun extractAtxHeaders(markdownUtf8: String): List<AtxHeaderSpan> {
        val rawJson = nativeExtractAtxHeadersJson(markdownUtf8)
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
