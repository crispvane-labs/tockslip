/*
 * Tockslip Portable Core — C-ABI FFI Header
 * Copyright 2026 Tockslip Contributors
 * SPDX-License-Identifier: Apache-2.0
 */

#ifndef TOCKSLIP_CORE_H
#define TOCKSLIP_CORE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Sanitizes raw Line-1 text into a 7-OS safe (macOS, Windows, Linux, ChromeOS,
 * AluminiumOS, iOS, Android) lowercase-hyphenated Unicode NFC slug capped at
 * <= 64 UTF-8 bytes on an extended grapheme boundary.
 * Caller must free the returned UTF-8 C string via tockslip_free_string().
 */
char *tockslip_sanitize_slug(const char *raw_line1);

/*
 * Formats a complete slip filename:
 * YYYY_DD_MMM_HH_mm_ss_A_<sequence>_<slug>.md (or without _<slug> if empty),
 * guaranteed <= 98 UTF-8 bytes.
 * Caller must free the returned UTF-8 C string via tockslip_free_string().
 */
char *tockslip_format_filename(
    int32_t year,
    uint32_t month,
    uint32_t day,
    uint32_t hour24,
    uint32_t minute,
    uint32_t second,
    uint64_t sequence_num,
    const char *raw_line1
);

/*
 * Formats a non-destructive external cloud-sync conflict fork filename:
 * <stem>_conflict_HH_mm_ss.md, strictly capped at <= 98 UTF-8 bytes on a valid
 * UTF-8 boundary across all 7 target operating systems.
 * Caller must free the returned UTF-8 C string via tockslip_free_string().
 */
char *tockslip_format_conflict_filename(
    const char *original_filename,
    uint32_t hour24,
    uint32_t minute,
    uint32_t second
);

/*
 * Scans a newline-delimited list of existing filenames in the target folder
 * and returns the next stateless ascending sequence index: max(existing_N) + 1
 * (starting at 1 when no numbered notes exist).
 */
uint64_t tockslip_next_sequence_index(const char *newline_separated_filenames);

/*
 * Computes the lowercase hex-encoded SHA-256 digest of a UTF-8 buffer for
 * pre-write external cloud-sync collision verification.
 * Caller must free the returned UTF-8 C string via tockslip_free_string().
 */
char *tockslip_sha256_hex(const uint8_t *data, size_t len);

/*
 * Evaluates a Google Core Boolean & Tag/Untagged Master Search Box query
 * against a single note's metadata and UTF-8 body.
 * date_ymd_int: integer YYYYMMDD (e.g. 20261209), or 0 if unknown.
 */
bool tockslip_matches_query(
    const char *query,
    const char *relative_filename,
    int32_t date_ymd_int,
    const char *body_utf8
);

/*
 * Extracts CommonMark ATX Markdown headers (# through ######) as a compact
 * UTF-8 JSON array: [{"level":1,"byte_start":0,"byte_end":10},...].
 * Caller must free the returned UTF-8 C string via tockslip_free_string().
 */
char *tockslip_extract_atx_headers_json(const char *markdown_utf8);

/*
 * Frees any heap-allocated C string returned by tockslip_* functions.
 */
void tockslip_free_string(char *ptr);

#ifdef __cplusplus
}
#endif

#endif /* TOCKSLIP_CORE_H */
