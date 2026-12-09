// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

//! 7-OS Universal Filename, Stateless Ascending Sequence & Chronological Parser
//! Validated for macOS, Windows, Linux, ChromeOS, AluminiumOS, iOS, and Android.

pub const MAX_SLUG_UTF8_BYTES: usize = 64;
pub const MAX_FILENAME_UTF8_BYTES: usize = 98;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedSlipFilename {
    pub year: i32,
    pub month: u32,
    pub day: u32,
    pub hour24: u32,
    pub minute: u32,
    pub second: u32,
    pub sequence: u64,
    pub slug: String,
    pub date_ymd_int: i32,
    pub sort_timestamp_key: i64,
}

pub fn month_abbrev(month: u32) -> &'static str {
    match month {
        1 => "Jan",
        2 => "Feb",
        3 => "Mar",
        4 => "Apr",
        5 => "May",
        6 => "Jun",
        7 => "Jul",
        8 => "Aug",
        9 => "Sep",
        10 => "Oct",
        11 => "Nov",
        12 => "Dec",
        _ => "Jan",
    }
}

pub fn parse_month_abbrev(s: &str) -> Option<u32> {
    match s.to_ascii_lowercase().as_str() {
        "jan" => Some(1),
        "feb" => Some(2),
        "mar" => Some(3),
        "apr" => Some(4),
        "may" => Some(5),
        "jun" => Some(6),
        "jul" => Some(7),
        "aug" => Some(8),
        "sep" => Some(9),
        "oct" => Some(10),
        "nov" => Some(11),
        "dec" => Some(12),
        _ => None,
    }
}

/// Returns true for Unicode bidirectional overrides, zero-width spoofing formatters,
/// and C0/C1 control codes that must be stripped unconditionally.
pub fn is_spoof_or_control_char(c: char) -> bool {
    let u = c as u32;
    c.is_control()
        || (0x200B..=0x200F).contains(&u) // ZWSP, ZWNJ, ZWJ, LRM, RLM
        || (0x202A..=0x202E).contains(&u) // LRE, RLE, PDF, LRO, RLO (U+202E extension spoofing)
        || (0x2060..=0x206F).contains(&u) // Word joiner & bidi isolates
        || u == 0xFEFF // BOM
        || u == 0xFFFE
        || u == 0xFFFF
}

/// Precomposes common macOS HFS+/Finder NFD Latin base + combining diacritic pairs
/// into canonical Unicode NFC codepoints before lowercase slug normalization.
fn precompose_nfd_pair(base: char, combining: char) -> Option<char> {
    match (base, combining) {
        ('a', '\u{0300}') | ('A', '\u{0300}') => Some('à'),
        ('a', '\u{0301}') | ('A', '\u{0301}') => Some('á'),
        ('a', '\u{0302}') | ('A', '\u{0302}') => Some('â'),
        ('a', '\u{0303}') | ('A', '\u{0303}') => Some('ã'),
        ('a', '\u{0308}') | ('A', '\u{0308}') => Some('ä'),
        ('a', '\u{030A}') | ('A', '\u{030A}') => Some('å'),
        ('c', '\u{0327}') | ('C', '\u{0327}') => Some('ç'),
        ('e', '\u{0300}') | ('E', '\u{0300}') => Some('è'),
        ('e', '\u{0301}') | ('E', '\u{0301}') => Some('é'),
        ('e', '\u{0302}') | ('E', '\u{0302}') => Some('ê'),
        ('e', '\u{0308}') | ('E', '\u{0308}') => Some('ë'),
        ('i', '\u{0300}') | ('I', '\u{0300}') => Some('ì'),
        ('i', '\u{0301}') | ('I', '\u{0301}') => Some('í'),
        ('i', '\u{0302}') | ('I', '\u{0302}') => Some('î'),
        ('i', '\u{0308}') | ('I', '\u{0308}') => Some('ï'),
        ('n', '\u{0303}') | ('N', '\u{0303}') => Some('ñ'),
        ('o', '\u{0300}') | ('O', '\u{0300}') => Some('ò'),
        ('o', '\u{0301}') | ('O', '\u{0301}') => Some('ó'),
        ('o', '\u{0302}') | ('O', '\u{0302}') => Some('ô'),
        ('o', '\u{0303}') | ('O', '\u{0303}') => Some('õ'),
        ('o', '\u{0308}') | ('O', '\u{0308}') => Some('ö'),
        ('u', '\u{0300}') | ('U', '\u{0300}') => Some('ù'),
        ('u', '\u{0301}') | ('U', '\u{0301}') => Some('ú'),
        ('u', '\u{0302}') | ('U', '\u{0302}') => Some('û'),
        ('u', '\u{0308}') | ('U', '\u{0308}') => Some('ü'),
        ('y', '\u{0301}') | ('Y', '\u{0301}') => Some('ý'),
        ('y', '\u{0308}') | ('Y', '\u{0308}') => Some('ÿ'),
        _ => None,
    }
}

fn is_combining_mark(c: char) -> bool {
    let u = c as u32;
    (0x0300..=0x036F).contains(&u)
        || (0x1AB0..=0x1AFF).contains(&u)
        || (0x1DC0..=0x1DFF).contains(&u)
        || (0x20D0..=0x20FF).contains(&u)
        || (0xFE20..=0xFE2F).contains(&u)
}

pub fn normalize_nfc_basic(input: &str) -> String {
    let mut chars = Vec::with_capacity(input.chars().count());
    for c in input.chars() {
        if is_spoof_or_control_char(c) {
            continue;
        }
        if is_combining_mark(c) {
            if let Some(&last) = chars.last() {
                if let Some(composed) = precompose_nfd_pair(last, c) {
                    chars.pop();
                    chars.push(composed);
                    continue;
                }
            }
            // Drop stray uncomposable combining marks to keep filenames clean across 7 OSes.
            continue;
        }
        chars.push(c);
    }
    chars.into_iter().collect()
}

pub fn is_windows_reserved_basename(candidate: &str) -> bool {
    let upper = candidate.trim_matches('.').to_ascii_uppercase();
    matches!(
        upper.as_str(),
        "CON"
            | "PRN"
            | "AUX"
            | "NUL"
            | "CONIN$"
            | "CONOUT$"
            | "COM0"
            | "COM1"
            | "COM2"
            | "COM3"
            | "COM4"
            | "COM5"
            | "COM6"
            | "COM7"
            | "COM8"
            | "COM9"
            | "COM¹"
            | "COM²"
            | "COM³"
            | "LPT0"
            | "LPT1"
            | "LPT2"
            | "LPT3"
            | "LPT4"
            | "LPT5"
            | "LPT6"
            | "LPT7"
            | "LPT8"
            | "LPT9"
            | "LPT¹"
            | "LPT²"
            | "LPT³"
    )
}

/// Sanitizes raw Line-1 body text into a 7-OS safe lowercase-hyphenated Unicode NFC slug
/// capped at <= 64 UTF-8 bytes on a character boundary (preserving Mandarin/CJK intact).
pub fn sanitize_line1_slug(raw_line1: &str) -> String {
    let first_line = raw_line1.lines().next().unwrap_or("");
    let nfc = normalize_nfc_basic(first_line);
    let trimmed_header = nfc.trim_start_matches(|c: char| c == '#' || c.is_whitespace());

    let mut slug = String::with_capacity(MAX_SLUG_UTF8_BYTES);
    let mut last_was_hyphen = true; // prevents leading hyphen

    for ch in trimmed_header.chars() {
        for lower_ch in ch.to_lowercase() {
            if lower_ch.is_alphanumeric() {
                let needed = lower_ch.len_utf8();
                if slug.len() + needed > MAX_SLUG_UTF8_BYTES {
                    return finalize_slug(slug);
                }
                slug.push(lower_ch);
                last_was_hyphen = false;
            } else if !last_was_hyphen {
                if slug.len() + 1 > MAX_SLUG_UTF8_BYTES {
                    return finalize_slug(slug);
                }
                slug.push('-');
                last_was_hyphen = true;
            }
        }
    }

    finalize_slug(slug)
}

fn finalize_slug(mut slug: String) -> String {
    while slug.ends_with('-') || slug.ends_with('.') || slug.ends_with(' ') {
        slug.pop();
    }
    while slug.starts_with('-') || slug.starts_with('.') || slug.starts_with(' ') {
        slug.remove(0);
    }
    if is_windows_reserved_basename(&slug) {
        slug.insert_str(0, "note-");
        while slug.len() > MAX_SLUG_UTF8_BYTES {
            slug.pop();
        }
        while slug.ends_with('-') {
            slug.pop();
        }
    }
    slug
}

/// Formats `YYYY_DD_MMM_HH_mm_ss_A_` (24 pure ASCII bytes).
pub fn format_timestamp_prefix(
    year: i32,
    month: u32,
    day: u32,
    hour24: u32,
    minute: u32,
    second: u32,
) -> String {
    let clamped_year = year.clamp(0, 9999);
    let clamped_month = month.clamp(1, 12);
    let clamped_day = day.clamp(1, 31);
    let clamped_h24 = hour24 % 24;
    let clamped_min = minute % 60;
    let clamped_sec = second % 60;

    let (hour12, meridiem) = match clamped_h24 {
        0 => (12, "AM"),
        1..=11 => (clamped_h24, "AM"),
        12 => (12, "PM"),
        _ => (clamped_h24 - 12, "PM"),
    };

    format!(
        "{:04}_{:02}_{}_{:02}_{:02}_{:02}_{}_",
        clamped_year,
        clamped_day,
        month_abbrev(clamped_month),
        hour12,
        clamped_min,
        clamped_sec,
        meridiem
    )
}

/// Formats `YYYY_DD_MMM_HH_mm_ss_A_<N>_<slug>.md` (or `YYYY_DD_MMM_HH_mm_ss_A_<N>.md` if slug is empty).
pub fn format_slip_filename(
    year: i32,
    month: u32,
    day: u32,
    hour24: u32,
    minute: u32,
    second: u32,
    sequence_num: u64,
    raw_line1: &str,
) -> String {
    let seq = sequence_num.max(1);
    let prefix = format_timestamp_prefix(year, month, day, hour24, minute, second);
    let slug = sanitize_line1_slug(raw_line1);

    if slug.is_empty() {
        format!("{}{}.md", prefix, seq)
    } else {
        let prefix_and_seq = format!("{}{}_", prefix, seq);
        let max_allowed_slug = MAX_FILENAME_UTF8_BYTES
            .saturating_sub(prefix_and_seq.len() + 3)
            .min(MAX_SLUG_UTF8_BYTES);
        let bounded_slug = truncate_utf8_on_char_boundary(&slug, max_allowed_slug)
            .trim_end_matches('-')
            .to_string();
        if bounded_slug.is_empty() {
            format!("{}{}.md", prefix, seq)
        } else {
            format!("{}{}.md", prefix_and_seq, bounded_slug)
        }
    }
}

fn truncate_utf8_on_char_boundary(s: &str, max_bytes: usize) -> &str {
    if s.len() <= max_bytes {
        return s;
    }
    let mut end = max_bytes;
    while end > 0 && !s.is_char_boundary(end) {
        end -= 1;
    }
    &s[..end]
}

/// Parses `YYYY_DD_MMM_HH_mm_ss_A_<N>[_<slug>].md` back into chronological and sequence fields.
pub fn parse_slip_filename(filename_or_relpath: &str) -> Option<ParsedSlipFilename> {
    let basename = filename_or_relpath
        .rsplit(['/', '\\'])
        .next()
        .unwrap_or(filename_or_relpath);
    let stem = basename
        .strip_suffix(".md")
        .or_else(|| basename.strip_suffix(".MD"))?;

    let mut parts = stem.splitn(9, '_');
    let year: i32 = parts.next()?.parse().ok()?;
    let day_str = parts.next()?;
    if day_str.len() != 2 {
        return None;
    }
    let day: u32 = day_str.parse().ok()?;
    let month_str = parts.next()?;
    let month = parse_month_abbrev(month_str)?;
    let hour12: u32 = parts.next()?.parse().ok()?;
    if !(1..=12).contains(&hour12) {
        return None;
    }
    let minute: u32 = parts.next()?.parse().ok()?;
    let second: u32 = parts.next()?.parse().ok()?;
    if minute >= 60 || second >= 60 {
        return None;
    }
    let meridiem = parts.next()?;
    let hour24 = match meridiem.to_ascii_uppercase().as_str() {
        "AM" => {
            if hour12 == 12 {
                0
            } else {
                hour12
            }
        }
        "PM" => {
            if hour12 == 12 {
                12
            } else {
                hour12 + 12
            }
        }
        _ => return None,
    };

    let seq_str = parts.next()?;
    let sequence: u64 = seq_str.parse().ok()?;
    let slug = parts.next().unwrap_or("").to_string();

    let date_ymd_int = year * 10_000 + (month as i32) * 100 + (day as i32);
    let sort_timestamp_key = (date_ymd_int as i64) * 100_0000
        + (hour24 as i64) * 10_000
        + (minute as i64) * 100
        + (second as i64);

    Some(ParsedSlipFilename {
        year,
        month,
        day,
        hour24,
        minute,
        second,
        sequence,
        slug,
        date_ymd_int,
        sort_timestamp_key,
    })
}

/// Statelessly computes `max(existing_N) + 1` across existing folder `.md` filenames
/// (starting at 1 when empty) without requiring any sync-prone counter file.
pub fn next_sequence_index<'a, I>(existing_filenames: I) -> u64
where
    I: IntoIterator<Item = &'a str>,
{
    let mut max_seq: u64 = 0;
    for name in existing_filenames {
        if let Some(parsed) = parse_slip_filename(name) {
            if parsed.sequence > max_seq {
                max_seq = parsed.sequence;
            }
        }
    }
    max_seq.saturating_add(1)
}

/// Resolves a collision-free filename against existing directory entries using
/// case-folded comparison (safe across case-sensitive Linux/ChromeOS/AluminiumOS
/// and case-insensitive macOS/Windows/iOS), incrementing `<N>` if needed.
pub fn resolve_non_colliding_filename<'a, I>(
    year: i32,
    month: u32,
    day: u32,
    hour24: u32,
    minute: u32,
    second: u32,
    raw_line1: &str,
    existing_filenames: I,
) -> (u64, String)
where
    I: IntoIterator<Item = &'a str>,
{
    let existing: Vec<String> = existing_filenames
        .into_iter()
        .map(|s| {
            s.rsplit(['/', '\\'])
                .next()
                .unwrap_or(s)
                .to_lowercase()
        })
        .collect();

    let mut seq = next_sequence_index(existing.iter().map(|s| s.as_str()));
    loop {
        let candidate = format_slip_filename(year, month, day, hour24, minute, second, seq, raw_line1);
        let candidate_lower = candidate.to_lowercase();
        if !existing.iter().any(|e| e == &candidate_lower) {
            return (seq, candidate);
        }
        seq = seq.saturating_add(1);
    }
}

/// Formats a sibling conflict filename when an external cloud-sync update occurs
/// while the local editor buffer has unsaved edits (`..._conflict_HH_mm_ss.md`),
/// strictly bounded to `MAX_FILENAME_UTF8_BYTES` (98 UTF-8 bytes).
pub fn format_conflict_filename(original_filename: &str, hour24: u32, minute: u32, second: u32) -> String {
    let basename = original_filename
        .rsplit(['/', '\\'])
        .next()
        .unwrap_or(original_filename);
    let stem = basename
        .strip_suffix(".md")
        .or_else(|| basename.strip_suffix(".MD"))
        .unwrap_or(basename);
    let suffix = format!("_conflict_{:02}_{:02}_{:02}.md", hour24 % 24, minute % 60, second % 60);
    let max_stem = MAX_FILENAME_UTF8_BYTES.saturating_sub(suffix.len());
    let bounded_stem = truncate_utf8_on_char_boundary(stem, max_stem).trim_end_matches('-');
    if bounded_stem.is_empty() {
        format!("slip{}", suffix)
    } else {
        format!("{}{}", bounded_stem, suffix)
    }
}
