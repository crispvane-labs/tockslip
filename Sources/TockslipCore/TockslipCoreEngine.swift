// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation

#if TOCKSLIP_RUST_FFI
@_silgen_name("tockslip_sanitize_slug")
private func ffi_sanitize_slug(_ rawLine1: UnsafePointer<CChar>?) -> UnsafeMutablePointer<CChar>?

@_silgen_name("tockslip_format_filename")
private func ffi_format_filename(
    _ year: Int32,
    _ month: UInt32,
    _ day: UInt32,
    _ hour24: UInt32,
    _ minute: UInt32,
    _ second: UInt32,
    _ sequenceNum: UInt64,
    _ rawLine1: UnsafePointer<CChar>?
) -> UnsafeMutablePointer<CChar>?

@_silgen_name("tockslip_next_sequence_index")
private func ffi_next_sequence_index(_ newlineSeparated: UnsafePointer<CChar>?) -> UInt64

@_silgen_name("tockslip_sha256_hex")
private func ffi_sha256_hex(_ data: UnsafePointer<UInt8>?, _ len: Int) -> UnsafeMutablePointer<CChar>?

@_silgen_name("tockslip_matches_query")
private func ffi_matches_query(
    _ query: UnsafePointer<CChar>?,
    _ relativeFilename: UnsafePointer<CChar>?,
    _ dateYmdInt: Int32,
    _ bodyUtf8: UnsafePointer<CChar>?
) -> Bool

@_silgen_name("tockslip_free_string")
private func ffi_free_string(_ ptr: UnsafeMutablePointer<CChar>?)
#endif

public struct ParsedSlipMetadata: Equatable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int
    public let hour24: Int
    public let minute: Int
    public let second: Int
    public let sequence: UInt64
    public let slug: String
    public let dateYMDInt: Int
    public let sortTimestampKey: Int64
}

public struct ATXHeaderSpan: Equatable, Sendable {
    public let nsRange: NSRange
    public let level: Int
    public let titleText: String
}

/// Deterministic specification engine mirroring `core/src/*.rs` bit-for-bit and routing
/// directly through the Rust staticlib C-ABI whenever compiled with `-DTOCKSLIP_RUST_FFI`.
public enum TockslipCoreEngine {
    public static let maxSlugUTF8Bytes = 64
    public static let maxFilenameUTF8Bytes = 98
    public static let maxQueryUTF8Bytes = 2_048
    public static let maxQueryNestingDepth = 32

    private static let monthAbbreviations = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    ]

    private static let windowsReservedBasenames: Set<String> = [
        "CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$",
        "COM0", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
        "COM¹", "COM²", "COM³",
        "LPT0", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9",
        "LPT¹", "LPT²", "LPT³"
    ]

    // MARK: - SHA-256 Pre-Write Collision Digest (Gate 12)

    public static func sha256Hex(_ data: Data) -> String {
        #if TOCKSLIP_RUST_FFI
        return data.withUnsafeBytes { rawBuf in
            let base = rawBuf.bindMemory(to: UInt8.self).baseAddress
            guard let cPtr = ffi_sha256_hex(base, data.count) else { return "" }
            defer { ffi_free_string(cPtr) }
            return String(cString: cPtr)
        }
        #else
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
        #endif
    }

    public static func sha256Hex(_ text: String) -> String {
        sha256Hex(Data(text.utf8))
    }

    // MARK: - 7-OS Safe Unicode NFC Slugger & Filename Engine (Gates 6, 7, 8, 9)

    private static func isSpoofOrControlScalar(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return CharacterSet.controlCharacters.contains(scalar)
            || (0x200B...0x200F).contains(v)
            || (0x202A...0x202E).contains(v)
            || (0x2060...0x206F).contains(v)
            || v == 0xFEFF
            || v == 0xFFFE
            || v == 0xFFFF
    }

    public static func sanitizeLine1Slug(_ rawLine1: String) -> String {
        #if TOCKSLIP_RUST_FFI
        return rawLine1.withCString { cStr in
            guard let outPtr = ffi_sanitize_slug(cStr) else { return "" }
            defer { ffi_free_string(outPtr) }
            return String(cString: outPtr)
        }
        #else
        let firstLine = rawLine1.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let strippedScalars = String.UnicodeScalarView(
            firstLine.unicodeScalars.filter { !isSpoofOrControlScalar($0) }
        )
        let nfc = String(strippedScalars).precomposedStringWithCanonicalMapping
        let trimmedHeader = nfc.drop { $0 == "#" || $0.isWhitespace }

        var slug = ""
        slug.reserveCapacity(maxSlugUTF8Bytes)
        var lastWasHyphen = true

        for ch in trimmedHeader {
            let lowered = String(ch).lowercased().precomposedStringWithCanonicalMapping
            for lch in lowered {
                let isAlphaNum = lch.isLetter || lch.isNumber
                if isAlphaNum {
                    let utf8Count = String(lch).utf8.count
                    if slug.utf8.count + utf8Count > maxSlugUTF8Bytes {
                        return finalizeSlug(slug)
                    }
                    slug.append(lch)
                    lastWasHyphen = false
                } else if !lastWasHyphen {
                    if slug.utf8.count + 1 > maxSlugUTF8Bytes {
                        return finalizeSlug(slug)
                    }
                    slug.append("-")
                    lastWasHyphen = true
                }
            }
        }
        return finalizeSlug(slug)
        #endif
    }

    private static func finalizeSlug(_ raw: String) -> String {
        var s = raw
        while let last = s.last, last == "-" || last == "." || last == " " {
            s.removeLast()
        }
        while let first = s.first, first == "-" || first == "." || first == " " {
            s.removeFirst()
        }
        let upperCheck = s.trimmingCharacters(in: CharacterSet(charactersIn: ".")).uppercased()
        if windowsReservedBasenames.contains(upperCheck) {
            s = truncateUTF8OnGraphemeBoundary("note-" + s, maxBytes: maxSlugUTF8Bytes)
            while s.last == "-" {
                s.removeLast()
            }
        }
        return s
    }

    private static func truncateUTF8OnGraphemeBoundary(_ text: String, maxBytes: Int) -> String {
        if text.utf8.count <= maxBytes {
            return text
        }
        var out = ""
        for ch in text {
            let cBytes = String(ch).utf8.count
            if out.utf8.count + cBytes > maxBytes {
                break
            }
            out.append(ch)
        }
        return out
    }

    public static func formatTimestampPrefix(
        year: Int,
        month: Int,
        day: Int,
        hour24: Int,
        minute: Int,
        second: Int
    ) -> String {
        let y = min(max(year, 0), 9999)
        let m = min(max(month, 1), 12)
        let d = min(max(day, 1), 31)
        let h24 = ((hour24 % 24) + 24) % 24
        let minClamped = ((minute % 60) + 60) % 60
        let secClamped = ((second % 60) + 60) % 60

        let hour12: Int
        let meridiem: String
        switch h24 {
        case 0:
            hour12 = 12
            meridiem = "AM"
        case 1...11:
            hour12 = h24
            meridiem = "AM"
        case 12:
            hour12 = 12
            meridiem = "PM"
        default:
            hour12 = h24 - 12
            meridiem = "PM"
        }

        return String(
            format: "%04d_%02d_%@_%02d_%02d_%02d_%@_",
            y, d, monthAbbreviations[m - 1], hour12, minClamped, secClamped, meridiem
        )
    }

    public static func formatSlipFilename(
        year: Int,
        month: Int,
        day: Int,
        hour24: Int,
        minute: Int,
        second: Int,
        sequence: UInt64,
        rawLine1: String
    ) -> String {
        #if TOCKSLIP_RUST_FFI
        return rawLine1.withCString { cStr in
            guard let outPtr = ffi_format_filename(
                Int32(year),
                UInt32(max(month, 1)),
                UInt32(max(day, 1)),
                UInt32(max(hour24, 0)),
                UInt32(max(minute, 0)),
                UInt32(max(second, 0)),
                max(sequence, 1),
                cStr
            ) else { return "" }
            defer { ffi_free_string(outPtr) }
            return String(cString: outPtr)
        }
        #else
        let seq = max(sequence, 1)
        let prefix = formatTimestampPrefix(
            year: year,
            month: month,
            day: day,
            hour24: hour24,
            minute: minute,
            second: second
        )
        let slug = sanitizeLine1Slug(rawLine1)
        if slug.isEmpty {
            return "\(prefix)\(seq).md"
        }
        let prefixAndSeq = "\(prefix)\(seq)_"
        let maxAllowedSlug = min(
            maxSlugUTF8Bytes,
            max(0, maxFilenameUTF8Bytes - (prefixAndSeq.utf8.count + 3))
        )
        var bounded = truncateUTF8OnGraphemeBoundary(slug, maxBytes: maxAllowedSlug)
        while bounded.last == "-" {
            bounded.removeLast()
        }
        if bounded.isEmpty {
            return "\(prefix)\(seq).md"
        }
        return "\(prefixAndSeq)\(bounded).md"
        #endif
    }

    public static func parseSlipFilename(_ filenameOrRelPath: String) -> ParsedSlipMetadata? {
        let basename = (filenameOrRelPath as NSString).lastPathComponent
        let stem: String
        if basename.hasSuffix(".md") || basename.hasSuffix(".MD") {
            stem = String(basename.dropLast(3))
        } else {
            return nil
        }

        let parts = stem.split(separator: "_", maxSplits: 8, omittingEmptySubsequences: false)
        guard parts.count >= 8 else { return nil }
        guard let year = Int(parts[0]),
              parts[1].count == 2,
              let day = Int(parts[1]),
              (1...31).contains(day) else { return nil }

        let mStr = parts[2].lowercased()
        guard let mIdx = monthAbbreviations.firstIndex(where: { $0.lowercased() == mStr }) else {
            return nil
        }
        let month = mIdx + 1

        guard let hour12 = Int(parts[3]), (1...12).contains(hour12),
              let minute = Int(parts[4]), (0..<60).contains(minute),
              let second = Int(parts[5]), (0..<60).contains(second) else {
            return nil
        }

        let meridiem = parts[6].uppercased()
        let hour24: Int
        if meridiem == "AM" {
            hour24 = (hour12 == 12) ? 0 : hour12
        } else if meridiem == "PM" {
            hour24 = (hour12 == 12) ? 12 : (hour12 + 12)
        } else {
            return nil
        }

        guard let sequence = UInt64(parts[7]) else { return nil }
        let slug = (parts.count == 9) ? String(parts[8]) : ""

        let dateYMD = year * 10_000 + month * 100 + day
        let sortKey = Int64(dateYMD) * 1_000_000
            + Int64(hour24) * 10_000
            + Int64(minute) * 100
            + Int64(second)

        return ParsedSlipMetadata(
            year: year,
            month: month,
            day: day,
            hour24: hour24,
            minute: minute,
            second: second,
            sequence: sequence,
            slug: slug,
            dateYMDInt: dateYMD,
            sortTimestampKey: sortKey
        )
    }

    public static func nextSequenceIndex(existingFilenames: [String]) -> UInt64 {
        #if TOCKSLIP_RUST_FFI
        let joined = existingFilenames.joined(separator: "\n")
        return joined.withCString { ffi_next_sequence_index($0) }
        #else
        var maxSeq: UInt64 = 0
        for name in existingFilenames {
            if let parsed = parseSlipFilename(name), parsed.sequence > maxSeq {
                maxSeq = parsed.sequence
            }
        }
        return maxSeq + 1
        #endif
    }

    public static func resolveNonCollidingFilename(
        date: Date,
        calendar: Calendar = .current,
        rawLine1: String,
        existingFilenames: [String]
    ) -> (sequence: UInt64, filename: String) {
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let lowerExisting = Set(existingFilenames.map { ($0 as NSString).lastPathComponent.lowercased() })
        var seq = nextSequenceIndex(existingFilenames: existingFilenames)

        while true {
            let candidate = formatSlipFilename(
                year: comps.year ?? 2026,
                month: comps.month ?? 1,
                day: comps.day ?? 1,
                hour24: comps.hour ?? 0,
                minute: comps.minute ?? 0,
                second: comps.second ?? 0,
                sequence: seq,
                rawLine1: rawLine1
            )
            if !lowerExisting.contains(candidate.lowercased()) {
                return (seq, candidate)
            }
            seq += 1
        }
    }

    public static func formatConflictFilename(
        originalFilename: String,
        date: Date,
        calendar: Calendar = .current,
        disambiguator: Int? = nil
    ) -> String {
        let basename = (originalFilename as NSString).lastPathComponent
        let stem: String
        if basename.hasSuffix(".md") || basename.hasSuffix(".MD") {
            stem = String(basename.dropLast(3))
        } else {
            stem = basename
        }
        let comps = calendar.dateComponents([.hour, .minute, .second], from: date)
        let disambigPart = (disambiguator ?? 1) > 1 ? "_\(disambiguator!)" : ""
        let suffix = String(
            format: "_conflict_%02d_%02d_%02d%@.md",
            comps.hour ?? 0,
            comps.minute ?? 0,
            comps.second ?? 0,
            disambigPart
        )
        let maxStem = max(0, maxFilenameUTF8Bytes - suffix.utf8.count)
        var bounded = truncateUTF8OnGraphemeBoundary(stem, maxBytes: maxStem)
        while bounded.last == "-" {
            bounded.removeLast()
        }
        if bounded.isEmpty {
            let fallback = truncateUTF8OnGraphemeBoundary("slip", maxBytes: maxStem)
            return fallback + suffix
        }
        return bounded + suffix
    }

    // MARK: - 2-Primitive ATX Header Lexer & 100% CommonMark Plain-Tag Extractor (Gates 5, 19, 22)

    public static func extractATXHeaders(_ body: String) -> [ATXHeaderSpan] {
        var spans: [ATXHeaderSpan] = []
        let nsText = body as NSString
        var location = 0

        while location < nsText.length {
            let lineRange = nsText.lineRange(for: NSRange(location: location, length: 0))
            let rawLine = nsText.substring(with: lineRange)
            let trimmedNewlines = rawLine.trimmingCharacters(in: .newlines)

            var hashCount = 0
            for ch in trimmedNewlines {
                if ch == "#" {
                    hashCount += 1
                } else {
                    break
                }
            }

            if (1...6).contains(hashCount) {
                let afterIdx = trimmedNewlines.index(trimmedNewlines.startIndex, offsetBy: hashCount)
                let remainder = trimmedNewlines[afterIdx...]
                if remainder.first == " " || remainder.first == "\t" {
                    let title = remainder.trimmingCharacters(in: .whitespaces)
                    if !title.isEmpty {
                        let cleanLen = (trimmedNewlines as NSString).length
                        spans.append(
                            ATXHeaderSpan(
                                nsRange: NSRange(location: lineRange.location, length: cleanLen),
                                level: hashCount,
                                titleText: title
                            )
                        )
                    }
                }
            }

            location = NSMaxRange(lineRange)
        }
        return spans
    }

    private static func isValidTagStart(_ ch: Character) -> Bool {
        ch == "_" || ch.isLetter
    }

    private static func isValidTagContinue(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber || ch == "_" || ch == "-" || ch == "/"
    }

    public static func extractPlainTags(_ body: String) -> Set<String> {
        var tags = Set<String>()
        extractLegacyYAMLFrontmatterTags(body, into: &tags)

        let chars = Array(body)
        var i = 0
        while i < chars.count {
            if chars[i] == "#" {
                let boundaryBefore = (i == 0) || chars[i - 1].isWhitespace
                if boundaryBefore && (i + 1 < chars.count) && isValidTagStart(chars[i + 1]) {
                    var token = ""
                    var j = i + 1
                    var invalidTrailing = false

                    while j < chars.count {
                        let c = chars[j]
                        if isValidTagContinue(c) {
                            token.append(c)
                            j += 1
                        } else if c.isWhitespace || [",", ".", ";", ":", ")", "]", "!", "?"].contains(c) {
                            break
                        } else {
                            invalidTrailing = true
                            break
                        }
                    }

                    let clean = token.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    if !invalidTrailing && !clean.isEmpty && clean.count <= 64 {
                        tags.insert(clean.lowercased().precomposedStringWithCanonicalMapping)
                    }
                    i = j
                    continue
                }
            }
            i += 1
        }
        return tags
    }

    private static func extractLegacyYAMLFrontmatterTags(_ body: String, into out: inout Set<String>) {
        let lines = body.components(separatedBy: .newlines)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return }

        var inTagsList = false
        for line in lines.dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." {
                break
            }
            if trimmed.hasPrefix("tags:") {
                let inline = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if inline.isEmpty {
                    inTagsList = true
                    continue
                }
                inTagsList = false
                let unbracketed = inline.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                for item in unbracketed.split(separator: ",") {
                    insertSanitizedYAMLTag(String(item), into: &out)
                }
            } else if inTagsList {
                if trimmed.hasPrefix("-") {
                    insertSanitizedYAMLTag(String(trimmed.dropFirst()), into: &out)
                } else if !trimmed.isEmpty && !line.hasPrefix(" ") && !line.hasPrefix("\t") {
                    inTagsList = false
                }
            }
        }
    }

    private static func insertSanitizedYAMLTag(_ raw: String, into out: inout Set<String>) {
        let cleaned = raw
            .trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'#"))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let first = cleaned.first,
              isValidTagStart(first),
              !cleaned.contains(where: \.isWhitespace),
              cleaned.allSatisfy(isValidTagContinue) else {
            return
        }
        out.insert(cleaned.lowercased().precomposedStringWithCanonicalMapping)
    }

    // MARK: - Google Core Boolean & Tag/Untagged Master Search Engine (Gate 19)

    public static func matchesBooleanQuery(
        query: String,
        relativeFilename: String,
        fallbackDateYMD: Int = 0,
        body: String
    ) -> Bool {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        if query.utf8.count > maxQueryUTF8Bytes {
            return false
        }
        #if TOCKSLIP_RUST_FFI
        return query.withCString { qPtr in
            relativeFilename.withCString { fPtr in
                body.withCString { bPtr in
                    ffi_matches_query(qPtr, fPtr, Int32(fallbackDateYMD), bPtr)
                }
            }
        }
        #else
        return BooleanQueryEvaluator.matches(
            query: query,
            relativeFilename: relativeFilename,
            fallbackDateYMD: fallbackDateYMD,
            body: body
        )
        #endif
    }

    /// Sanitizes incoming text so visual color-emoji / graphical emoticon conversions
    /// and inline object attachments (`\u{FFFC}`) are never accepted into plain-text notes.
    /// Preserves literal ASCII emoticons (`:)`, `:-)`, `<3`), digits (`0-9`), `#tags`,
    /// ATX headers, accented Latin, and CJK/Mandarin intact.
    public static func sanitizePlainTextNoVisualEmoticons(_ raw: String) -> String {
        let normalizedNewlines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var result = String()
        result.reserveCapacity(normalizedNewlines.count)

        for ch in normalizedNewlines {
            let scalars = ch.unicodeScalars
            // Drop any graphical color-emoji cluster (e.g. 😀, 🔥, 👍, flags, keycap sequences)
            // and any object-replacement attachment placeholder (U+FFFC).
            let hasVisualEmojiCluster = scalars.contains { scalar in
                let v = scalar.value
                if v == 0xFFFC || v == 0x20E3 {
                    return true
                }
                // Skin-tone modifiers & Regional Indicator flag pairs
                if (0x1F3FB...0x1F3FF).contains(v) || (0x1F1E6...0x1F1FF).contains(v) {
                    return true
                }
                return scalar.properties.isEmojiPresentation
            }
            if hasVisualEmojiCluster {
                continue
            }

            // Strip Variation Selector-16 (U+FE0F) so text-capable Unicode symbols
            // (e.g. ❤, ☺, ★, ✓) never convert into graphical Apple Color Emoji bitmaps.
            var filteredScalars = String.UnicodeScalarView()
            for scalar in scalars where scalar.value != 0xFE0F {
                filteredScalars.append(scalar)
            }
            if !filteredScalars.isEmpty {
                result.append(String(filteredScalars))
            }
        }
        return result
    }
}

// MARK: - Recursive-Descent Google Boolean AST Evaluator

private enum BooleanQueryEvaluator {
    indirect enum Expr {
        case matchAll
        case matchNone
        case or([Expr])
        case and([Expr])
        case not(Expr)
        case phrase(String)
        case term(value: String, prefixWildcard: Bool)
        case hasTag
        case isUntagged
        case tag(pattern: String, prefixWildcard: Bool)
        case inTitle(value: String, prefixWildcard: Bool)
        case filename(String)
        case afterDate(Int)
        case beforeDate(Int)
    }

    enum Token: Equatable {
        case lParen
        case rParen
        case minus
        case andOp
        case orOp
        case quoted(String)
        case word(String)
    }

    struct Document {
        let relativeFilenameLower: String
        let dateYMD: Int
        let bodyLower: String
        let titleAndHeadersLower: String
        let tags: Set<String>
    }

    static func matches(
        query: String,
        relativeFilename: String,
        fallbackDateYMD: Int,
        body: String
    ) -> Bool {
        guard query.utf8.count <= TockslipCoreEngine.maxQueryUTF8Bytes else {
            return false
        }
        let tokens = tokenize(query)
        var pos = 0
        var depth = 0
        var overflowed = false
        let expr = parseQuery(tokens: tokens, pos: &pos, depth: &depth, overflowed: &overflowed)
        if overflowed {
            return false
        }

        let parsed = TockslipCoreEngine.parseSlipFilename(relativeFilename)
        let dateYMD = (parsed?.dateYMDInt ?? 0) > 0 ? (parsed?.dateYMDInt ?? 0) : fallbackDateYMD
        let headers = TockslipCoreEngine.extractATXHeaders(body)
        let firstLine = body.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        var titleBuf = firstLine
        if let slug = parsed?.slug, !slug.isEmpty {
            titleBuf += " " + slug
        }
        for h in headers {
            titleBuf += "\n" + h.titleText
        }

        let doc = Document(
            relativeFilenameLower: relativeFilename.lowercased().precomposedStringWithCanonicalMapping,
            dateYMD: dateYMD,
            bodyLower: body.lowercased().precomposedStringWithCanonicalMapping,
            titleAndHeadersLower: titleBuf.lowercased().precomposedStringWithCanonicalMapping,
            tags: TockslipCoreEngine.extractPlainTags(body)
        )
        return evaluate(expr, against: doc)
    }

    private static func tokenize(_ query: String) -> [Token] {
        var tokens: [Token] = []
        let chars = Array(query)
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace {
                i += 1
                continue
            }
            if c == "(" {
                tokens.append(.lParen)
                i += 1
                continue
            }
            if c == ")" {
                tokens.append(.rParen)
                i += 1
                continue
            }
            if c == "|" {
                tokens.append(.orOp)
                i += 1
                continue
            }
            if c == "-" && (i + 1 < chars.count) && !chars[i + 1].isWhitespace && chars[i + 1] != ")" {
                tokens.append(.minus)
                i += 1
                continue
            }
            if c == "\"" {
                i += 1
                var phrase = ""
                while i < chars.count && chars[i] != "\"" {
                    phrase.append(chars[i])
                    i += 1
                }
                if i < chars.count && chars[i] == "\"" {
                    i += 1
                }
                tokens.append(.quoted(phrase))
                continue
            }

            var word = ""
            while i < chars.count {
                let ch = chars[i]
                if ch.isWhitespace || ch == "(" || ch == ")" || ch == "|" {
                    break
                }
                if ch == "\"" {
                    i += 1
                    while i < chars.count && chars[i] != "\"" {
                        word.append(chars[i])
                        i += 1
                    }
                    if i < chars.count && chars[i] == "\"" {
                        i += 1
                    }
                    continue
                }
                word.append(ch)
                i += 1
            }

            if word == "AND" {
                tokens.append(.andOp)
            } else if word == "OR" {
                tokens.append(.orOp)
            } else if !word.isEmpty {
                tokens.append(.word(word))
            }
        }
        return tokens
    }

    private static func parseQuery(tokens: [Token], pos: inout Int, depth: inout Int, overflowed: inout Bool) -> Expr {
        guard !tokens.isEmpty else { return .matchAll }
        let expr = parseOr(tokens: tokens, pos: &pos, depth: &depth, overflowed: &overflowed)
        return overflowed ? .matchNone : expr
    }

    private static func parseOr(tokens: [Token], pos: inout Int, depth: inout Int, overflowed: inout Bool) -> Expr {
        guard !overflowed else { return .matchNone }
        var items = [parseAnd(tokens: tokens, pos: &pos, depth: &depth, overflowed: &overflowed)]
        while !overflowed && pos < tokens.count && tokens[pos] == .orOp {
            pos += 1
            if pos >= tokens.count || tokens[pos] == .rParen {
                break
            }
            items.append(parseAnd(tokens: tokens, pos: &pos, depth: &depth, overflowed: &overflowed))
        }
        if overflowed { return .matchNone }
        return items.count == 1 ? items[0] : .or(items)
    }

    private static func parseAnd(tokens: [Token], pos: inout Int, depth: inout Int, overflowed: inout Bool) -> Expr {
        guard !overflowed else { return .matchNone }
        var items: [Expr] = []
        while !overflowed && pos < tokens.count {
            let tok = tokens[pos]
            if tok == .rParen || tok == .orOp {
                break
            }
            if tok == .andOp {
                pos += 1
                continue
            }
            items.append(parseUnary(tokens: tokens, pos: &pos, depth: &depth, overflowed: &overflowed))
        }
        if overflowed { return .matchNone }
        if items.isEmpty { return .matchAll }
        return items.count == 1 ? items[0] : .and(items)
    }

    private static func parseUnary(tokens: [Token], pos: inout Int, depth: inout Int, overflowed: inout Bool) -> Expr {
        guard !overflowed else { return .matchNone }
        if pos < tokens.count && tokens[pos] == .minus {
            if depth >= TockslipCoreEngine.maxQueryNestingDepth {
                overflowed = true
                return .matchNone
            }
            depth += 1
            pos += 1
            let inner = parseUnary(tokens: tokens, pos: &pos, depth: &depth, overflowed: &overflowed)
            depth -= 1
            return overflowed ? .matchNone : .not(inner)
        }
        return parsePrimary(tokens: tokens, pos: &pos, depth: &depth, overflowed: &overflowed)
    }

    private static func parsePrimary(tokens: [Token], pos: inout Int, depth: inout Int, overflowed: inout Bool) -> Expr {
        guard !overflowed else { return .matchNone }
        guard pos < tokens.count else { return .matchAll }
        let tok = tokens[pos]
        pos += 1

        switch tok {
        case .lParen:
            if depth >= TockslipCoreEngine.maxQueryNestingDepth {
                overflowed = true
                return .matchNone
            }
            depth += 1
            let inner = parseOr(tokens: tokens, pos: &pos, depth: &depth, overflowed: &overflowed)
            depth -= 1
            if pos < tokens.count && tokens[pos] == .rParen {
                pos += 1
            }
            return overflowed ? .matchNone : inner
        case .quoted(let phrase):
            return .phrase(phrase.lowercased().precomposedStringWithCanonicalMapping)
        case .word(let word):
            return parseWordOperator(word)
        case .minus:
            if depth >= TockslipCoreEngine.maxQueryNestingDepth {
                overflowed = true
                return .matchNone
            }
            depth += 1
            let inner = parsePrimary(tokens: tokens, pos: &pos, depth: &depth, overflowed: &overflowed)
            depth -= 1
            return overflowed ? .matchNone : .not(inner)
        case .andOp, .orOp, .rParen:
            return .matchAll
        }
    }

    private static func splitWildcard(_ raw: String) -> (String, Bool) {
        let normalized = raw.lowercased().precomposedStringWithCanonicalMapping
        if normalized.hasSuffix("*") {
            return (String(normalized.dropLast()), true)
        }
        return (normalized, false)
    }

    private static func parseYMD(_ raw: String) -> Int? {
        let parts = raw.split { $0 == "-" || $0 == "/" }
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]), (1...12).contains(m),
              let d = Int(parts[2]), (1...31).contains(d) else {
            return nil
        }
        return y * 10_000 + m * 100 + d
    }

    private static func parseWordOperator(_ word: String) -> Expr {
        let lower = word.lowercased().precomposedStringWithCanonicalMapping
        if lower == "has:tag" || lower == "has:tags" || lower == "is:tagged" {
            return .hasTag
        }
        if lower == "is:untagged" || lower == "has:notag" || lower == "has:notags" {
            return .isUntagged
        }
        if word.hasPrefix("#") {
            let rest = String(word.dropFirst())
            let isSlashWild = rest.hasSuffix("/*")
            let (pat, wild) = splitWildcard(rest)
            let cleaned = isSlashWild
                ? pat.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/"
                : pat.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !cleaned.isEmpty {
                return .tag(pattern: cleaned, prefixWildcard: wild || isSlashWild)
            }
        }
        if let colonIdx = word.firstIndex(of: ":") {
            let op = word[..<colonIdx].lowercased()
            let val = String(word[word.index(after: colonIdx)...])
            if !val.isEmpty {
                switch op {
                case "tag":
                    let unhashed = val.hasPrefix("#") ? String(val.dropFirst()) : val
                    let isSlashWild = unhashed.hasSuffix("/*")
                    let (pat, wild) = splitWildcard(unhashed)
                    let cleaned = isSlashWild
                        ? pat.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/"
                        : pat.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    return .tag(pattern: cleaned, prefixWildcard: wild || isSlashWild)
                case "intitle", "inheader":
                    let (v, wild) = splitWildcard(val)
                    return .inTitle(value: v, prefixWildcard: wild)
                case "filename":
                    return .filename(val.lowercased().precomposedStringWithCanonicalMapping)
                case "after":
                    if let ymd = parseYMD(val) { return .afterDate(ymd) }
                case "before":
                    if let ymd = parseYMD(val) { return .beforeDate(ymd) }
                default:
                    break
                }
            }
        }
        let (val, wild) = splitWildcard(word)
        return .term(value: val, prefixWildcard: wild)
    }

    private static func containsWordPrefix(_ haystack: String, prefix: String) -> Bool {
        guard !prefix.isEmpty else { return true }
        let tokens = haystack.split { !$0.isLetter && !$0.isNumber && $0 != "_" && $0 != "-" }
        return tokens.contains { $0.hasPrefix(prefix) }
    }

    private static func evaluate(_ expr: Expr, against doc: Document) -> Bool {
        switch expr {
        case .matchAll:
            return true
        case .matchNone:
            return false
        case .or(let list):
            return list.contains { evaluate($0, against: doc) }
        case .and(let list):
            return list.allSatisfy { evaluate($0, against: doc) }
        case .not(let inner):
            return !evaluate(inner, against: doc)
        case .phrase(let phrase):
            return doc.bodyLower.contains(phrase) || doc.relativeFilenameLower.contains(phrase)
        case .term(let val, let wild):
            if wild {
                return containsWordPrefix(doc.bodyLower, prefix: val)
                    || containsWordPrefix(doc.relativeFilenameLower, prefix: val)
            }
            return doc.bodyLower.contains(val) || doc.relativeFilenameLower.contains(val)
        case .hasTag:
            return !doc.tags.isEmpty
        case .isUntagged:
            return doc.tags.isEmpty
        case .tag(let pat, let wild):
            if wild {
                return doc.tags.contains { $0.hasPrefix(pat) }
            }
            return doc.tags.contains(pat)
        case .inTitle(let val, let wild):
            if wild {
                return containsWordPrefix(doc.titleAndHeadersLower, prefix: val)
            }
            return doc.titleAndHeadersLower.contains(val)
        case .filename(let sub):
            return doc.relativeFilenameLower.contains(sub)
        case .afterDate(let minYMD):
            return doc.dateYMD > 0 && doc.dateYMD >= minYMD
        case .beforeDate(let maxYMD):
            return doc.dateYMD > 0 && doc.dateYMD <= maxYMD
        }
    }
}
