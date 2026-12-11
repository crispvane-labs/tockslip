// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

//! Tockslip Portable Clean-Room Core Library (`tockslip-core`).
//!
//! Zero external crate dependencies. Exposes both idiomatic safe Rust modules
//! and a stable C-ABI FFI surface (`include/tockslip_core.h`) for Native Swift 6
//! on macOS and future Windows, Linux, ChromeOS, AluminiumOS, iOS, and Android shells.

pub mod filename;
pub mod lexer;
pub mod search;
pub mod sha256;

use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::slice;

fn cstr_to_str<'a>(ptr: *const c_char) -> &'a str {
    if ptr.is_null() {
        return "";
    }
    // SAFETY: Caller passes a valid NUL-terminated C string pointer.
    unsafe { CStr::from_ptr(ptr) }.to_str().unwrap_or("")
}

fn string_to_c_char(s: String) -> *mut c_char {
    let cleaned = s.replace('\0', "");
    CString::new(cleaned)
        .unwrap_or_else(|_| CString::new("").expect("empty CString"))
        .into_raw()
}

#[no_mangle]
pub extern "C" fn tockslip_sanitize_slug(raw_line1: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let input = cstr_to_str(raw_line1);
        string_to_c_char(filename::sanitize_line1_slug(input))
    }))
    .unwrap_or_else(|_| string_to_c_char(String::new()))
}

#[no_mangle]
pub extern "C" fn tockslip_format_filename(
    year: i32,
    month: u32,
    day: u32,
    hour24: u32,
    minute: u32,
    second: u32,
    sequence_num: u64,
    raw_line1: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let line1 = cstr_to_str(raw_line1);
        let formatted = filename::format_slip_filename(
            year,
            month,
            day,
            hour24,
            minute,
            second,
            sequence_num,
            line1,
        );
        string_to_c_char(formatted)
    }))
    .unwrap_or_else(|_| string_to_c_char(String::new()))
}

#[no_mangle]
pub extern "C" fn tockslip_format_conflict_filename(
    original_filename: *const c_char,
    hour24: u32,
    minute: u32,
    second: u32,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let orig = cstr_to_str(original_filename);
        let formatted = filename::format_conflict_filename(orig, hour24, minute, second);
        string_to_c_char(formatted)
    }))
    .unwrap_or_else(|_| string_to_c_char(String::new()))
}

#[no_mangle]
pub extern "C" fn tockslip_next_sequence_index(newline_separated_filenames: *const c_char) -> u64 {
    catch_unwind(AssertUnwindSafe(|| {
        let raw = cstr_to_str(newline_separated_filenames);
        filename::next_sequence_index(raw.lines().filter(|l| !l.trim().is_empty()))
    }))
    .unwrap_or(1)
}

#[no_mangle]
pub extern "C" fn tockslip_sha256_hex(data: *const u8, len: usize) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let bytes: &[u8] = if data.is_null() || len == 0 {
            &[]
        } else {
            // SAFETY: Caller passes valid byte slice of length `len`.
            unsafe { slice::from_raw_parts(data, len) }
        };
        string_to_c_char(sha256::sha256_hex(bytes))
    }))
    .unwrap_or_else(|_| string_to_c_char(String::new()))
}

#[no_mangle]
pub extern "C" fn tockslip_matches_query(
    query: *const c_char,
    relative_filename: *const c_char,
    date_ymd_int: i32,
    body_utf8: *const c_char,
) -> bool {
    catch_unwind(AssertUnwindSafe(|| {
        let q = cstr_to_str(query);
        let fname = cstr_to_str(relative_filename);
        let body = cstr_to_str(body_utf8);
        search::matches_boolean_query(q, fname, date_ymd_int, body)
    }))
    .unwrap_or(false)
}

#[no_mangle]
pub extern "C" fn tockslip_extract_atx_headers_json(markdown_utf8: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let md = cstr_to_str(markdown_utf8);
        let headers = lexer::extract_atx_headers(md);
        let mut json = String::from("[");
        for (idx, h) in headers.iter().enumerate() {
            if idx > 0 {
                json.push(',');
            }
            json.push_str(&format!(
                "{{\"level\":{},\"byte_start\":{},\"byte_end\":{}}}",
                h.level, h.byte_start, h.byte_end
            ));
        }
        json.push(']');
        string_to_c_char(json)
    }))
    .unwrap_or_else(|_| string_to_c_char(String::from("[]")))
}

#[no_mangle]
pub extern "C" fn tockslip_free_string(ptr: *mut c_char) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if !ptr.is_null() {
            // SAFETY: Pointer was allocated via `CString::into_raw` in this library.
            unsafe {
                drop(CString::from_raw(ptr));
            }
        }
    }));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_sha256_rfc6234_vectors() {
        assert_eq!(
            sha256::sha256_hex(b""),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        );
        assert_eq!(
            sha256::sha256_hex(b"abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
    }

    #[test]
    fn test_timestamp_and_dynamic_ascending_filename() {
        let f1 = filename::format_slip_filename(
            2026,
            12,
            9,
            17,
            51,
            22,
            1,
            "# Koha Z39.50 Checklist",
        );
        assert_eq!(f1, "2026_09_Dec_05_51_22_PM_1_koha-z39-50-checklist.md");

        let f2 = filename::format_slip_filename(2026, 12, 9, 17, 53, 10, 2, "Idea");
        assert_eq!(f2, "2026_09_Dec_05_53_10_PM_2_idea.md");

        let next = filename::next_sequence_index([f1.as_str(), f2.as_str(), "ReadMe.md"]);
        assert_eq!(next, 3);
    }

    #[test]
    fn test_7os_bidi_nfc_cjk_and_byte_budget() {
        // Bidi Right-to-Left Override U+202E + Windows forbidden chars + Mandarin CJK + NFD e\u{0301}
        let dirty = "# Cafe\u{0301} \u{202E}gpj.exe :*?\"<>| 圖書館編目筆記 BSBINS516   ...";
        let fname = filename::format_slip_filename(2026, 12, 9, 9, 5, 3, 42, dirty);
        assert!(!fname.contains('\u{202E}'));
        assert!(fname.contains("café"));
        assert!(fname.contains("圖書館編目筆記"));
        assert!(fname.len() <= filename::MAX_FILENAME_UTF8_BYTES);
    }

    #[test]
    fn test_windows_reserved_device_guard() {
        assert_eq!(filename::sanitize_line1_slug("CON"), "note-con");
        assert_eq!(filename::sanitize_line1_slug("aux.md"), "aux-md");
    }

    #[test]
    fn test_2primitive_headers_and_commonmark_plain_tags() {
        let note = "# Cataloguing Guide\nVisit https://example.com/page#anchor in C# (#1).\n#!/bin/zsh\nTrack #bsbins516 #library/koha #book-notes and reject #multi word#";
        let headers = lexer::extract_atx_headers(note);
        assert_eq!(headers.len(), 1);
        assert_eq!(headers[0].level, 1);
        assert_eq!(headers[0].title_text, "Cataloguing Guide");

        let tags = lexer::extract_plain_tags(note);
        assert!(tags.contains("bsbins516"));
        assert!(tags.contains("library/koha"));
        assert!(tags.contains("book-notes"));
        assert!(!tags.contains("anchor"));
        assert!(!tags.contains("1"));
        assert!(!tags.contains("word"));
    }

    #[test]
    fn test_google_boolean_and_tag_untagged_queries() {
        let tagged_note = "# Weekly Review\nKoha Z39.50 MARC 21 import completed.\n#swinburne #library/koha";
        let untagged_note = "# Draft Scratchpad\nKoha draft thoughts without tags.";

        assert!(search::matches_boolean_query(
            "has:tag",
            "2026_09_Dec_05_51_22_PM_1_weekly-review.md",
            0,
            tagged_note
        ));
        assert!(!search::matches_boolean_query(
            "has:tag",
            "2026_09_Dec_05_53_10_PM_2_draft.md",
            0,
            untagged_note
        ));
        assert!(search::matches_boolean_query(
            "-has:tag",
            "2026_09_Dec_05_53_10_PM_2_draft.md",
            0,
            untagged_note
        ));
        assert!(search::matches_boolean_query(
            "is:untagged koha",
            "2026_09_Dec_05_53_10_PM_2_draft.md",
            0,
            untagged_note
        ));
        assert!(search::matches_boolean_query(
            "(koha OR alma) \"marc 21\" tag:library/* -draft after:2026-12-01 before:2026-12-31",
            "2026_09_Dec_05_51_22_PM_1_weekly-review.md",
            0,
            tagged_note
        ));
        assert!(search::matches_boolean_query(
            "intitle:\"weekly review\" librar*",
            "2026_09_Dec_05_51_22_PM_1_weekly-review.md",
            0,
            tagged_note
        ));
    }

    #[test]
    fn test_conflict_filename_obeys_98_byte_ceiling() {
        let long_stem = "a".repeat(90);
        let original = format!("{}.md", long_stem);
        let conflict = filename::format_conflict_filename(&original, 14, 22, 9);
        assert!(conflict.len() <= filename::MAX_FILENAME_UTF8_BYTES);
        assert!(conflict.ends_with("_conflict_14_22_09.md"));
    }

    #[test]
    fn test_search_rejects_oversized_and_deeply_nested_queries() {
        let note = "# Alpha\nalpha beta";
        let oversized = "alpha ".repeat(500);
        assert!(oversized.len() > search::MAX_QUERY_UTF8_BYTES);
        assert!(!search::matches_boolean_query(&oversized, "a.md", 0, note));

        let deep = format!("{}alpha{}", "(".repeat(40), ")".repeat(40));
        assert!(!search::matches_boolean_query(&deep, "a.md", 0, note));
    }

    #[test]
    fn test_c_abi_format_conflict_filename() {
        let orig = CString::new(format!("{}.md", "b".repeat(92))).expect("valid CString");
        let ptr = tockslip_format_conflict_filename(orig.as_ptr(), 9, 5, 3);
        assert!(!ptr.is_null());
        let out = unsafe { CStr::from_ptr(ptr) }.to_str().expect("valid UTF-8").to_string();
        tockslip_free_string(ptr);
        assert!(out.len() <= filename::MAX_FILENAME_UTF8_BYTES);
        assert!(out.ends_with("_conflict_09_05_03.md"));
    }

    #[test]
    fn test_c_abi_extract_atx_headers_json() {
        let md = CString::new("# Heading One\nPlain line\n## Heading Two").expect("valid CString");
        let ptr = tockslip_extract_atx_headers_json(md.as_ptr());
        assert!(!ptr.is_null());
        let out = unsafe { CStr::from_ptr(ptr) }.to_str().expect("valid UTF-8").to_string();
        tockslip_free_string(ptr);
        assert_eq!(
            out,
            "[{\"level\":1,\"byte_start\":0,\"byte_end\":13},{\"level\":2,\"byte_start\":25,\"byte_end\":39}]"
        );
    }
}
