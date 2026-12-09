// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

//! Recursive-Descent Google Core Boolean & Tag/Untagged Master Search Box Engine.
//!
//! Supported Operators (zero space after `:` or `-`):
//! - Space / `AND`: implicit or explicit conjunction
//! - `OR` (or `|`): disjunction
//! - `-`: negation (`-term`, `-"phrase"`, `-(...)`, `-has:tag`, `-tag:name`)
//! - `"..."`: exact contiguous phrase
//! - `( ... )`: parenthetical grouping
//! - `prefix*`: prefix wildcard truncation
//! - `has:tag`: notes with >= 1 plain-text tag
//! - `-has:tag` / `is:untagged`: notes with 0 tags
//! - `tag:<name>` / `#<name>` (supports `tag:prefix*` / `tag:parent/*`)
//! - `intitle:<term>` / `inheader:<term>`: ATX headers + Line 1 + filename slug
//! - `filename:<term>`: relative filename / subfolder match
//! - `after:YYYY-MM-DD` / `before:YYYY-MM-DD`: date range filter

use std::collections::BTreeSet;

use crate::filename::parse_slip_filename;
use crate::lexer::{extract_atx_headers, extract_plain_tags};

pub const MAX_QUERY_UTF8_BYTES: usize = 2_048;
pub const MAX_NESTING_DEPTH: usize = 32;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum QueryExpr {
    MatchAll,
    MatchNone,
    Or(Vec<QueryExpr>),
    And(Vec<QueryExpr>),
    Not(Box<QueryExpr>),
    Phrase(String),
    Term { value: String, prefix_wildcard: bool },
    HasTag,
    IsUntagged,
    Tag { pattern: String, prefix_wildcard: bool },
    InTitle { value: String, prefix_wildcard: bool },
    Filename(String),
    AfterDate(i32),
    BeforeDate(i32),
}

#[derive(Debug, Clone)]
pub struct NoteSearchDocument {
    pub relative_filename_lower: String,
    pub date_ymd_int: i32,
    pub body_lower: String,
    pub title_and_headers_lower: String,
    pub tags: BTreeSet<String>,
}

impl NoteSearchDocument {
    pub fn from_note(relative_filename: &str, fallback_date_ymd: i32, body: &str) -> Self {
        let parsed = parse_slip_filename(relative_filename);
        let date_ymd_int = parsed
            .as_ref()
            .map(|p| p.date_ymd_int)
            .filter(|&d| d > 0)
            .unwrap_or(fallback_date_ymd);

        let headers = extract_atx_headers(body);
        let first_line = body.lines().next().unwrap_or("");
        let mut title_buf = String::new();
        title_buf.push_str(first_line);
        if let Some(p) = &parsed {
            title_buf.push(' ');
            title_buf.push_str(&p.slug);
        }
        for h in headers {
            title_buf.push('\n');
            title_buf.push_str(&h.title_text);
        }

        Self {
            relative_filename_lower: relative_filename.to_lowercase(),
            date_ymd_int,
            body_lower: body.to_lowercase(),
            title_and_headers_lower: title_buf.to_lowercase(),
            tags: extract_plain_tags(body),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum Token {
    LParen,
    RParen,
    Minus,
    And,
    Or,
    Quoted(String),
    Word(String),
}

fn tokenize(query: &str) -> Vec<Token> {
    let mut tokens = Vec::new();
    let chars: Vec<char> = query.chars().collect();
    let mut i = 0usize;

    while i < chars.len() {
        let c = chars[i];
        if c.is_whitespace() {
            i += 1;
            continue;
        }
        if c == '(' {
            tokens.push(Token::LParen);
            i += 1;
            continue;
        }
        if c == ')' {
            tokens.push(Token::RParen);
            i += 1;
            continue;
        }
        if c == '|' {
            tokens.push(Token::Or);
            i += 1;
            continue;
        }
        if c == '-' && i + 1 < chars.len() && !chars[i + 1].is_whitespace() && chars[i + 1] != ')' {
            tokens.push(Token::Minus);
            i += 1;
            continue;
        }
        if c == '"' {
            i += 1;
            let mut phrase = String::new();
            while i < chars.len() && chars[i] != '"' {
                phrase.push(chars[i]);
                i += 1;
            }
            if i < chars.len() && chars[i] == '"' {
                i += 1;
            }
            tokens.push(Token::Quoted(phrase));
            continue;
        }

        let mut word = String::new();
        while i < chars.len() {
            let ch = chars[i];
            if ch.is_whitespace() || ch == '(' || ch == ')' || ch == '|' {
                break;
            }
            if ch == '"' {
                // Support operator:"quoted value" cleanly (e.g. intitle:"weekly review")
                i += 1;
                while i < chars.len() && chars[i] != '"' {
                    word.push(chars[i]);
                    i += 1;
                }
                if i < chars.len() && chars[i] == '"' {
                    i += 1;
                }
                continue;
            }
            word.push(ch);
            i += 1;
        }

        if word == "AND" {
            tokens.push(Token::And);
        } else if word == "OR" {
            tokens.push(Token::Or);
        } else if !word.is_empty() {
            tokens.push(Token::Word(word));
        }
    }

    tokens
}

struct Parser {
    tokens: Vec<Token>,
    pos: usize,
    depth: usize,
    overflowed: bool,
}

impl Parser {
    fn new(tokens: Vec<Token>) -> Self {
        Self { tokens, pos: 0, depth: 0, overflowed: false }
    }

    fn peek(&self) -> Option<&Token> {
        self.tokens.get(self.pos)
    }

    fn next(&mut self) -> Option<Token> {
        if self.pos < self.tokens.len() {
            let tok = self.tokens[self.pos].clone();
            self.pos += 1;
            Some(tok)
        } else {
            None
        }
    }

    fn parse_query(&mut self) -> QueryExpr {
        if self.tokens.is_empty() {
            return QueryExpr::MatchAll;
        }
        let expr = self.parse_or();
        if self.overflowed {
            QueryExpr::MatchNone
        } else {
            expr
        }
    }

    fn parse_or(&mut self) -> QueryExpr {
        if self.overflowed {
            return QueryExpr::MatchNone;
        }
        let mut items = vec![self.parse_and()];
        while !self.overflowed && matches!(self.peek(), Some(Token::Or)) {
            self.next();
            if self.peek().is_none() || matches!(self.peek(), Some(Token::RParen)) {
                break;
            }
            items.push(self.parse_and());
        }
        if self.overflowed {
            return QueryExpr::MatchNone;
        }
        if items.len() == 1 {
            items.remove(0)
        } else {
            QueryExpr::Or(items)
        }
    }

    fn parse_and(&mut self) -> QueryExpr {
        if self.overflowed {
            return QueryExpr::MatchNone;
        }
        let mut items = Vec::new();
        while !self.overflowed {
            let Some(tok) = self.peek() else { break };
            match tok {
                Token::RParen | Token::Or => break,
                Token::And => {
                    self.next();
                    continue;
                }
                _ => items.push(self.parse_unary()),
            }
        }
        if self.overflowed {
            return QueryExpr::MatchNone;
        }
        match items.len() {
            0 => QueryExpr::MatchAll,
            1 => items.remove(0),
            _ => QueryExpr::And(items),
        }
    }

    fn parse_unary(&mut self) -> QueryExpr {
        if self.overflowed {
            return QueryExpr::MatchNone;
        }
        if matches!(self.peek(), Some(Token::Minus)) {
            if self.depth >= MAX_NESTING_DEPTH {
                self.overflowed = true;
                return QueryExpr::MatchNone;
            }
            self.depth += 1;
            self.next();
            let inner = self.parse_unary();
            self.depth -= 1;
            if self.overflowed {
                return QueryExpr::MatchNone;
            }
            return QueryExpr::Not(Box::new(inner));
        }
        self.parse_primary()
    }

    fn parse_primary(&mut self) -> QueryExpr {
        if self.overflowed {
            return QueryExpr::MatchNone;
        }
        match self.next() {
            Some(Token::LParen) => {
                if self.depth >= MAX_NESTING_DEPTH {
                    self.overflowed = true;
                    return QueryExpr::MatchNone;
                }
                self.depth += 1;
                let expr = self.parse_or();
                self.depth -= 1;
                if matches!(self.peek(), Some(Token::RParen)) {
                    self.next();
                }
                if self.overflowed { QueryExpr::MatchNone } else { expr }
            }
            Some(Token::Quoted(phrase)) => QueryExpr::Phrase(phrase.to_lowercase()),
            Some(Token::Word(w)) => parse_word_operator(&w),
            Some(Token::Minus) => {
                if self.depth >= MAX_NESTING_DEPTH {
                    self.overflowed = true;
                    return QueryExpr::MatchNone;
                }
                self.depth += 1;
                let inner = self.parse_primary();
                self.depth -= 1;
                if self.overflowed { QueryExpr::MatchNone } else { QueryExpr::Not(Box::new(inner)) }
            }
            Some(Token::And) | Some(Token::Or) | Some(Token::RParen) | None => QueryExpr::MatchAll,
        }
    }
}

fn split_wildcard(raw: &str) -> (String, bool) {
    if let Some(stripped) = raw.strip_suffix('*') {
        (stripped.to_lowercase(), true)
    } else {
        (raw.to_lowercase(), false)
    }
}

fn parse_ymd_int(raw: &str) -> Option<i32> {
    let parts: Vec<&str> = raw.split(['-', '/']).collect();
    if parts.len() != 3 {
        return None;
    }
    let y: i32 = parts[0].parse().ok()?;
    let m: i32 = parts[1].parse().ok()?;
    let d: i32 = parts[2].parse().ok()?;
    if !(1..=12).contains(&m) || !(1..=31).contains(&d) {
        return None;
    }
    Some(y * 10_000 + m * 100 + d)
}

fn parse_word_operator(word: &str) -> QueryExpr {
    let lower = word.to_lowercase();
    if lower == "has:tag" || lower == "has:tags" || lower == "is:tagged" {
        return QueryExpr::HasTag;
    }
    if lower == "is:untagged" || lower == "has:notag" || lower == "has:notags" {
        return QueryExpr::IsUntagged;
    }
    if let Some(rest) = word.strip_prefix('#') {
        let clean = rest.trim_matches('/');
        if !clean.is_empty() {
            let (pattern, prefix_wildcard) = split_wildcard(clean);
            return QueryExpr::Tag {
                pattern: pattern.trim_end_matches('/').to_string(),
                prefix_wildcard: prefix_wildcard || rest.ends_with("/*"),
            };
        }
    }
    if let Some((op, val)) = word.split_once(':') {
        let op_lower = op.to_ascii_lowercase();
        if !val.is_empty() {
            match op_lower.as_str() {
                "tag" => {
                    let clean = val.trim_start_matches('#');
                    let is_slash_wild = clean.ends_with("/*");
                    let (pattern, prefix_wildcard) = split_wildcard(clean);
                    return QueryExpr::Tag {
                        pattern: if is_slash_wild {
                            format!("{}/", pattern.trim_end_matches('/'))
                        } else {
                            pattern.trim_matches('/').to_string()
                        },
                        prefix_wildcard: prefix_wildcard || is_slash_wild,
                    };
                }
                "intitle" | "inheader" => {
                    let (value, prefix_wildcard) = split_wildcard(val);
                    return QueryExpr::InTitle { value, prefix_wildcard };
                }
                "filename" => {
                    return QueryExpr::Filename(val.to_lowercase());
                }
                "after" => {
                    if let Some(ymd) = parse_ymd_int(val) {
                        return QueryExpr::AfterDate(ymd);
                    }
                }
                "before" => {
                    if let Some(ymd) = parse_ymd_int(val) {
                        return QueryExpr::BeforeDate(ymd);
                    }
                }
                _ => {}
            }
        }
    }

    let (value, prefix_wildcard) = split_wildcard(word);
    QueryExpr::Term { value, prefix_wildcard }
}

pub fn parse_boolean_query(query: &str) -> QueryExpr {
    let tokens = tokenize(query);
    let mut parser = Parser::new(tokens);
    parser.parse_query()
}

fn contains_word_prefix(haystack_lower: &str, prefix_lower: &str) -> bool {
    if prefix_lower.is_empty() {
        return true;
    }
    for token in haystack_lower.split(|c: char| !c.is_alphanumeric() && c != '_' && c != '-') {
        if token.starts_with(prefix_lower) {
            return true;
        }
    }
    false
}

pub fn evaluate_query_expr(expr: &QueryExpr, doc: &NoteSearchDocument) -> bool {
    match expr {
        QueryExpr::MatchAll => true,
        QueryExpr::MatchNone => false,
        QueryExpr::Or(items) => items.iter().any(|e| evaluate_query_expr(e, doc)),
        QueryExpr::And(items) => items.iter().all(|e| evaluate_query_expr(e, doc)),
        QueryExpr::Not(inner) => !evaluate_query_expr(inner, doc),
        QueryExpr::Phrase(phrase) => {
            doc.body_lower.contains(phrase) || doc.relative_filename_lower.contains(phrase)
        }
        QueryExpr::Term { value, prefix_wildcard } => {
            if *prefix_wildcard {
                contains_word_prefix(&doc.body_lower, value)
                    || contains_word_prefix(&doc.relative_filename_lower, value)
            } else {
                doc.body_lower.contains(value) || doc.relative_filename_lower.contains(value)
            }
        }
        QueryExpr::HasTag => !doc.tags.is_empty(),
        QueryExpr::IsUntagged => doc.tags.is_empty(),
        QueryExpr::Tag { pattern, prefix_wildcard } => {
            if *prefix_wildcard {
                doc.tags.iter().any(|t| t.starts_with(pattern))
            } else {
                doc.tags.contains(pattern)
            }
        }
        QueryExpr::InTitle { value, prefix_wildcard } => {
            if *prefix_wildcard {
                contains_word_prefix(&doc.title_and_headers_lower, value)
            } else {
                doc.title_and_headers_lower.contains(value)
            }
        }
        QueryExpr::Filename(sub) => doc.relative_filename_lower.contains(sub),
        QueryExpr::AfterDate(min_ymd) => doc.date_ymd_int > 0 && doc.date_ymd_int >= *min_ymd,
        QueryExpr::BeforeDate(max_ymd) => doc.date_ymd_int > 0 && doc.date_ymd_int <= *max_ymd,
    }
}

pub fn matches_boolean_query(
    query: &str,
    relative_filename: &str,
    fallback_date_ymd: i32,
    body: &str,
) -> bool {
    if query.len() > MAX_QUERY_UTF8_BYTES {
        return false;
    }
    if query.trim().is_empty() {
        return true;
    }
    let expr = parse_boolean_query(query);
    let doc = NoteSearchDocument::from_note(relative_filename, fallback_date_ymd, body);
    evaluate_query_expr(&expr, &doc)
}

/// Static Zero-PII Help Menu Command Reference Catalog (never logs private user search queries).
pub const STATIC_HELP_OPERATORS_CATALOG: &[(&str, &str, &str)] = &[
    ("term1 term2 / term1 AND term2", "Match notes containing all terms", "koha z3950"),
    ("term1 OR term2", "Match notes containing either term", "koha OR alma"),
    ("-term / -\"phrase\" / -(...)", "Exclude notes matching expression", "cataloguing -draft"),
    ("\"exact phrase\"", "Match exact contiguous phrase", "\"marc 21 record\""),
    ("( ... )", "Group boolean precedence", "(koha OR folio) -archive"),
    ("prefix*", "Match words starting with prefix", "librar*"),
    ("has:tag", "Filter all notes with at least one tag", "has:tag"),
    ("-has:tag / is:untagged", "Filter all untagged notes (zero tags)", "-has:tag"),
    ("tag:<name> / #<name>", "Match specific CommonMark single-token tag", "tag:bsbins*"),
    ("-tag:<name> / -#<name>", "Exclude notes with specific tag", "has:tag -tag:archive"),
    ("intitle:<term>", "Match ATX Headers (#..######) or Line 1 / slug", "intitle:\"weekly review\""),
    ("filename:<term>", "Match .md filename or subfolder path", "filename:2026_09_Dec"),
    ("after:YYYY-MM-DD", "Filter notes created on or after date", "after:2026-01-01"),
    ("before:YYYY-MM-DD", "Filter notes created on or before date", "before:2026-12-31"),
];
