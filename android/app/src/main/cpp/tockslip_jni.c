/*
 * Tockslip Android JNI Bridge (Zero External Crates, 16 KB ELF Aligned, Raw UTF-8 jbyteArray)
 * Copyright 2026 Tockslip Contributors
 * SPDX-License-Identifier: Apache-2.0
 *
 * Uses raw UTF-8 jbyteArray marshalling instead of JNI Modified UTF-8 (`GetStringUTFChars` /
 * `NewStringUTF`) so 4-byte Unicode scalars (e.g., CJK Extension B) can never trigger ART
 * CheckJNI SIGABRT crashes.
 */

#include <jni.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include "tockslip_core.h"

static char *jbytearray_to_cstr(JNIEnv *env, jbyteArray arr) {
    if (arr == NULL) {
        char *empty = (char *)malloc(1);
        if (empty != NULL) {
            empty[0] = '\0';
        }
        return empty;
    }
    jsize len = (*env)->GetArrayLength(env, arr);
    if (len < 0) {
        len = 0;
    }
    char *buf = (char *)malloc((size_t)len + 1U);
    if (buf == NULL) {
        return NULL;
    }
    if (len > 0) {
        (*env)->GetByteArrayRegion(env, arr, 0, len, (jbyte *)buf);
        for (jsize i = 0; i < len; i++) {
            if (buf[i] == '\0') {
                buf[i] = ' ';
            }
        }
    }
    buf[len] = '\0';
    return buf;
}

static jbyteArray cstr_to_jbytearray_and_free(JNIEnv *env, char *cstr) {
    if (cstr == NULL) {
        return (*env)->NewByteArray(env, 0);
    }
    size_t len = strlen(cstr);
    jbyteArray out = (*env)->NewByteArray(env, (jsize)len);
    if (out != NULL && len > 0) {
        (*env)->SetByteArrayRegion(env, out, 0, (jsize)len, (const jbyte *)cstr);
    }
    tockslip_free_string(cstr);
    return out;
}

JNIEXPORT jbyteArray JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeSanitizeSlugBytes(
    JNIEnv *env,
    jobject thiz,
    jbyteArray rawLine1Utf8
) {
    (void)thiz;
    char *c_line1 = jbytearray_to_cstr(env, rawLine1Utf8);
    char *out = tockslip_sanitize_slug(c_line1 ? c_line1 : "");
    free(c_line1);
    return cstr_to_jbytearray_and_free(env, out);
}

JNIEXPORT jbyteArray JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeFormatFilenameBytes(
    JNIEnv *env,
    jobject thiz,
    jint year,
    jint month,
    jint day,
    jint hour24,
    jint minute,
    jint second,
    jlong sequenceNum,
    jbyteArray rawLine1Utf8
) {
    (void)thiz;
    char *c_line1 = jbytearray_to_cstr(env, rawLine1Utf8);
    uint64_t seq = sequenceNum > 0 ? (uint64_t)sequenceNum : 1ULL;
    char *out = tockslip_format_filename(
        (int32_t)year,
        (uint32_t)month,
        (uint32_t)day,
        (uint32_t)hour24,
        (uint32_t)minute,
        (uint32_t)second,
        seq,
        c_line1 ? c_line1 : ""
    );
    free(c_line1);
    return cstr_to_jbytearray_and_free(env, out);
}

JNIEXPORT jbyteArray JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeFormatConflictFilenameBytes(
    JNIEnv *env,
    jobject thiz,
    jbyteArray originalFilenameUtf8,
    jint hour24,
    jint minute,
    jint second
) {
    (void)thiz;
    char *c_orig = jbytearray_to_cstr(env, originalFilenameUtf8);
    char *out = tockslip_format_conflict_filename(
        c_orig ? c_orig : "",
        (uint32_t)hour24,
        (uint32_t)minute,
        (uint32_t)second
    );
    free(c_orig);
    return cstr_to_jbytearray_and_free(env, out);
}

JNIEXPORT jlong JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeNextSequenceIndexBytes(
    JNIEnv *env,
    jobject thiz,
    jbyteArray newlineSeparatedFilenamesUtf8
) {
    (void)thiz;
    char *c_list = jbytearray_to_cstr(env, newlineSeparatedFilenamesUtf8);
    uint64_t next_idx = tockslip_next_sequence_index(c_list ? c_list : "");
    free(c_list);
    return (jlong)next_idx;
}

JNIEXPORT jbyteArray JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeSha256HexBytes(
    JNIEnv *env,
    jobject thiz,
    jbyteArray data
) {
    (void)thiz;
    if (data == NULL) {
        return cstr_to_jbytearray_and_free(env, tockslip_sha256_hex(NULL, 0));
    }
    jsize len = (*env)->GetArrayLength(env, data);
    jbyte *bytes = (*env)->GetByteArrayElements(env, data, NULL);
    if (bytes == NULL) {
        return NULL;
    }
    char *out = tockslip_sha256_hex((const uint8_t *)bytes, len > 0 ? (size_t)len : 0U);
    (*env)->ReleaseByteArrayElements(env, data, bytes, JNI_ABORT);
    return cstr_to_jbytearray_and_free(env, out);
}

JNIEXPORT jboolean JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeMatchesQueryBytes(
    JNIEnv *env,
    jobject thiz,
    jbyteArray queryUtf8,
    jbyteArray relativeFilenameUtf8,
    jint dateYmdInt,
    jbyteArray bodyUtf8
) {
    (void)thiz;
    char *c_q = jbytearray_to_cstr(env, queryUtf8);
    char *c_fname = jbytearray_to_cstr(env, relativeFilenameUtf8);
    char *c_body = jbytearray_to_cstr(env, bodyUtf8);

    bool matched = tockslip_matches_query(
        c_q ? c_q : "",
        c_fname ? c_fname : "",
        (int32_t)dateYmdInt,
        c_body ? c_body : ""
    );

    free(c_q);
    free(c_fname);
    free(c_body);
    return matched ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jbyteArray JNICALL
Java_org_crispvane_tockslip_core_TockslipNativeBridge_nativeExtractAtxHeadersJsonBytes(
    JNIEnv *env,
    jobject thiz,
    jbyteArray markdownUtf8
) {
    (void)thiz;
    char *c_md = jbytearray_to_cstr(env, markdownUtf8);
    char *out = tockslip_extract_atx_headers_json(c_md ? c_md : "");
    free(c_md);
    return cstr_to_jbytearray_and_free(env, out);
}
