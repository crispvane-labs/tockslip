/*
 * Tockslip Android JNI Bridge (Zero External Crates, 16 KB ELF Aligned)
 * Copyright 2026 Tockslip Contributors
 * SPDX-License-Identifier: Apache-2.0
 */

#include <jni.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include "tockslip_core.h"

static jstring cstr_to_jstring_and_free(JNIEnv *env, char *cstr) {
    if (cstr == NULL) {
        return (*env)->NewStringUTF(env, "");
    }
    jstring result = (*env)->NewStringUTF(env, cstr);
    tockslip_free_string(cstr);
    return result;
}

JNIEXPORT jstring JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeSanitizeSlug(
    JNIEnv *env,
    jobject thiz,
    jstring rawLine1
) {
    (void)thiz;
    const char *c_line1 = rawLine1 ? (*env)->GetStringUTFChars(env, rawLine1, NULL) : "";
    char *out = tockslip_sanitize_slug(c_line1);
    if (rawLine1) {
        (*env)->ReleaseStringUTFChars(env, rawLine1, c_line1);
    }
    return cstr_to_jstring_and_free(env, out);
}

JNIEXPORT jstring JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeFormatFilename(
    JNIEnv *env,
    jobject thiz,
    jint year,
    jint month,
    jint day,
    jint hour24,
    jint minute,
    jint second,
    jlong sequenceNum,
    jstring rawLine1
) {
    (void)thiz;
    const char *c_line1 = rawLine1 ? (*env)->GetStringUTFChars(env, rawLine1, NULL) : "";
    uint64_t seq = sequenceNum > 0 ? (uint64_t)sequenceNum : 1ULL;
    char *out = tockslip_format_filename(
        (int32_t)year,
        (uint32_t)month,
        (uint32_t)day,
        (uint32_t)hour24,
        (uint32_t)minute,
        (uint32_t)second,
        seq,
        c_line1
    );
    if (rawLine1) {
        (*env)->ReleaseStringUTFChars(env, rawLine1, c_line1);
    }
    return cstr_to_jstring_and_free(env, out);
}

JNIEXPORT jstring JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeFormatConflictFilename(
    JNIEnv *env,
    jobject thiz,
    jstring originalFilename,
    jint hour24,
    jint minute,
    jint second
) {
    (void)thiz;
    const char *c_orig = originalFilename ? (*env)->GetStringUTFChars(env, originalFilename, NULL) : "";
    char *out = tockslip_format_conflict_filename(
        c_orig,
        (uint32_t)hour24,
        (uint32_t)minute,
        (uint32_t)second
    );
    if (originalFilename) {
        (*env)->ReleaseStringUTFChars(env, originalFilename, c_orig);
    }
    return cstr_to_jstring_and_free(env, out);
}

JNIEXPORT jlong JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeNextSequenceIndex(
    JNIEnv *env,
    jobject thiz,
    jstring newlineSeparatedFilenames
) {
    (void)thiz;
    const char *c_list = newlineSeparatedFilenames
        ? (*env)->GetStringUTFChars(env, newlineSeparatedFilenames, NULL)
        : "";
    uint64_t next_idx = tockslip_next_sequence_index(c_list);
    if (newlineSeparatedFilenames) {
        (*env)->ReleaseStringUTFChars(env, newlineSeparatedFilenames, c_list);
    }
    return (jlong)next_idx;
}

JNIEXPORT jstring JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeSha256Hex(
    JNIEnv *env,
    jobject thiz,
    jbyteArray data
) {
    (void)thiz;
    if (data == NULL) {
        return cstr_to_jstring_and_free(env, tockslip_sha256_hex(NULL, 0));
    }
    jsize len = (*env)->GetArrayLength(env, data);
    jbyte *bytes = (*env)->GetByteArrayElements(env, data, NULL);
    char *out = tockslip_sha256_hex((const uint8_t *)bytes, (size_t)len);
    (*env)->ReleaseByteArrayElements(env, data, bytes, JNI_ABORT);
    return cstr_to_jstring_and_free(env, out);
}

JNIEXPORT jboolean JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeMatchesQuery(
    JNIEnv *env,
    jobject thiz,
    jstring query,
    jstring relativeFilename,
    jint dateYmdInt,
    jstring bodyUtf8
) {
    (void)thiz;
    const char *c_q = query ? (*env)->GetStringUTFChars(env, query, NULL) : "";
    const char *c_fname = relativeFilename ? (*env)->GetStringUTFChars(env, relativeFilename, NULL) : "";
    const char *c_body = bodyUtf8 ? (*env)->GetStringUTFChars(env, bodyUtf8, NULL) : "";

    bool matched = tockslip_matches_query(c_q, c_fname, (int32_t)dateYmdInt, c_body);

    if (query) {
        (*env)->ReleaseStringUTFChars(env, query, c_q);
    }
    if (relativeFilename) {
        (*env)->ReleaseStringUTFChars(env, relativeFilename, c_fname);
    }
    if (bodyUtf8) {
        (*env)->ReleaseStringUTFChars(env, bodyUtf8, c_body);
    }
    return matched ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jstring JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeExtractAtxHeadersJson(
    JNIEnv *env,
    jobject thiz,
    jstring markdownUtf8
) {
    (void)thiz;
    const char *c_md = markdownUtf8 ? (*env)->GetStringUTFChars(env, markdownUtf8, NULL) : "";
    char *out = tockslip_extract_atx_headers_json(c_md);
    if (markdownUtf8) {
        (*env)->ReleaseStringUTFChars(env, markdownUtf8, c_md);
    }
    return cstr_to_jstring_and_free(env, out);
}
