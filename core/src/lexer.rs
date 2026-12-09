// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

//! 2-Primitive Editor Header Lexer & Background 100% CommonMark Plain-Tag Extractor.
//!
//! Visual primitives inside the editor are strictly limited to:
//! 1. Plain UTF-8 Text (urls and #words render as normal unstyled, unclickable text)
//! 2. ATX Markdown Headers (`# ` through `###### `)

use std::collections::BTreeSet;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HeaderSpan {
    pub byte_start: usize,
    pub byte_end: usize,
    pub level: u8,
    pub title_text: String,
}

/// Extracts ATX Markdown Header spans (`H1`..=`H6`) across UTF-8 note text.
/// Lines without whitespace after `#` (such as `#koha` or `#!/bin/zsh`) are plain text.
pub fn extract_atx_headers(body: &str) -> Vec<HeaderSpan> {
    let mut spans = Vec::new();
    let mut offset = 0usize;

    for raw_line in body.split_inclusive('\n') {
        let line_len = raw_line.len();
        let trimmed_end = raw_line.trim_end_matches(['\r', '\n']);

        let hash_count = trimmed_end.bytes().take_while(|&b| b == b'#').count();
        if (1..=6).contains(&hash_count) {
            let after_hashes = &trimmed_end[hash_count..];
            if after_hashes.starts_with(' ') || after_hashes.starts_with('\t') {
                let title = after_hashes.trim().to_string();
                if !title.is_empty() {
                    spans.push(HeaderSpan {
                        byte_start: offset,
                        byte_end: offset + trimmed_end.len(),
                        level: hash_count as u8,
                        title_text: title,
                    });
                }
            }
        }

        offset += line_len;
    }

    spans
}

fn is_valid_tag_start(c: char) -> bool {
    c == '_' || c.is_alphabetic()
}

fn is_valid_tag_continue(c: char) -> bool {
    c.is_alphanumeric() || c == '_' || c == '-' || c == '/'
}

/// Background search-index extractor for 100% CommonMark single-token plain-text tags
/// (`#koha`, `#book-notes`, `#book_notes`, `#圖書館`, `#library/koha`) plus read-only
/// compatibility with legacy YAML frontmatter `tags:` arrays/lists.
///
/// Rejects:
/// - ATX headers (`# Heading`)
/// - Mid-word or URL-fragment hashes (`C#`, `https://example.com/page#section`)
/// - Pure numeric issue references (`#1`, `#42`) and shebangs (`#!/bin/zsh`)
/// - Non-standard multi-word `#tag with spaces#` closing-hash constructs
pub fn extract_plain_tags(body: &str) -> BTreeSet<String> {
    let mut tags = BTreeSet::new();
    extract_legacy_yaml_frontmatter_tags(body, &mut tags);

    let chars: Vec<(usize, char)> = body.char_indices().collect();
    let mut i = 0usize;

    while i < chars.len() {
        let (_, ch) = chars[i];
        if ch == '#' {
            let preceded_by_boundary = if i == 0 {
                true
            } else {
                chars[i - 1].1.is_whitespace()
            };

            if preceded_by_boundary && i + 1 < chars.len() {
                let first_tag_ch = chars[i + 1].1;
                if is_valid_tag_start(first_tag_ch) {
                    let mut token = String::new();
                    let mut j = i + 1;
                    let mut invalid_trailing = false;

                    while j < chars.len() {
                        let c = chars[j].1;
                        if is_valid_tag_continue(c) {
                            token.push(c);
                            j += 1;
                        } else if c.is_whitespace()
                            || matches!(c, ',' | '.' | ';' | ':' | ')' | ']' | '!' | '?')
                        {
                            break;
                        } else {
                            // Rejects `#multi#` closing-hash or `#!/bin/zsh` or `page#a=b`
                            invalid_trailing = true;
                            break;
                        }
                    }

                    let clean = token.trim_matches('/');
                    if !invalid_trailing && !clean.is_empty() && clean.chars().count() <= 64 {
                        tags.insert(clean.to_lowercase());
                    }
                    i = j;
                    continue;
                }
            }
        }
        i += 1;
    }

    tags
}

fn extract_legacy_yaml_frontmatter_tags(body: &str, out: &mut BTreeSet<String>) {
    let mut lines = body.lines();
    if lines.next().map(|l| l.trim()) != Some("---") {
        return;
    }

    let mut in_tags_list = false;
    for line in lines {
        let trimmed = line.trim();
        if trimmed == "---" || trimmed == "..." {
            break;
        }
        if let Some(rest) = trimmed.strip_prefix("tags:") {
            let inline = rest.trim();
            if inline.is_empty() {
                in_tags_list = true;
                continue;
            }
            in_tags_list = false;
            let unbracketed = inline.trim_start_matches('[').trim_end_matches(']');
            for item in unbracketed.split(',') {
                insert_sanitized_yaml_tag(item, out);
            }
        } else if in_tags_list {
            if let Some(item) = trimmed.strip_prefix('-') {
                insert_sanitized_yaml_tag(item, out);
            } else if !trimmed.is_empty() && !line.starts_with(' ') && !line.starts_with('\t') {
                in_tags_list = false;
            }
        }
    }
}

fn insert_sanitized_yaml_tag(raw: &str, out: &mut BTreeSet<String>) {
    let cleaned = raw
        .trim()
        .trim_matches(['"', '\''])
        .trim_start_matches('#')
        .trim_matches('/');
    if !cleaned.is_empty()
        && !cleaned.chars().any(|c| c.is_whitespace())
        && cleaned.chars().next().map(is_valid_tag_start).unwrap_or(false)
        && cleaned.chars().all(is_valid_tag_continue)
    {
        out.insert(cleaned.to_lowercase());
    }
}
