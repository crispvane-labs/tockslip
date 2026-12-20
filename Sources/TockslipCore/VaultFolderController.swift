// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation

public struct VaultNoteEntry: Equatable, Identifiable, Sendable {
    public var id: String { relativePath }
    public let url: URL
    public let relativePath: String
    public let filename: String
    public let parsedSlip: ParsedSlipMetadata?
    public let fallbackDateYMD: Int
    public let fallbackTimestamp: TimeInterval
}

public enum SaveOutcome: Equatable, Sendable {
    case emptyDraftNotPersisted
    case unchangedClean
    case adoptedExternalChange(String)
    case skippedExternalDeletion
    case saved(URL)
    case renamedAndSaved(oldURL: URL, newURL: URL)
    case conflictForked(conflictURL: URL)
}

public struct NoteReadResult: Equatable, Sendable {
    public let text: String
    public let isValidUTF8: Bool
    public let rawSHA256: String
}

public enum ExternalChangeOutcome: Equatable, Sendable {
    case unchanged
    case cleanHotReloaded(String)
    case dirtyRequiresConflictFork
}

/// Manages a single active editing session bound to an immutable `sessionID`
/// so background atomic slug renames never blur `NSTextView` focus or IME state.
public final class ActiveNoteSession {
    public let sessionID: UUID
    public let creationDate: Date
    public var targetSubfolderRelativePath: String?
    public private(set) var fileURL: URL?
    public private(set) var assignedSequence: UInt64?
    public private(set) var isFilenameFrozen: Bool
    public private(set) var lastDiskSHA256: String?
    public private(set) var lastSnapshotDate: Date?
    public private(set) var isNonUTF8Legacy: Bool
    public var buffer: String
    public var isDirty: Bool

    /// Gate 21: Every new `Cmd + N` note starts with a 100% empty plain-text buffer (`""`).
    public init(creationDate: Date = Date(), targetSubfolderRelativePath: String? = nil) {
        self.sessionID = UUID()
        self.creationDate = creationDate
        self.targetSubfolderRelativePath = targetSubfolderRelativePath
        self.fileURL = nil
        self.assignedSequence = nil
        self.isFilenameFrozen = false
        self.lastDiskSHA256 = nil
        self.lastSnapshotDate = nil
        self.isNonUTF8Legacy = false
        self.buffer = ""
        self.isDirty = false
    }

    public init(
        existingURL: URL,
        content: String,
        isNonUTF8Legacy: Bool = false,
        rawDiskSHA256: String? = nil,
        loadedAt: Date = Date()
    ) {
        self.sessionID = UUID()
        self.creationDate = loadedAt
        self.targetSubfolderRelativePath = nil
        self.fileURL = existingURL
        self.assignedSequence = TockslipCoreEngine.parseSlipFilename(existingURL.lastPathComponent)?.sequence
        self.isFilenameFrozen = true
        self.lastDiskSHA256 = rawDiskSHA256 ?? TockslipCoreEngine.sha256Hex(content)
        self.lastSnapshotDate = nil
        self.isNonUTF8Legacy = isNonUTF8Legacy
        self.buffer = content
        self.isDirty = false
    }

    public func freezeFilenameForFutureSessions() {
        if fileURL != nil {
            isFilenameFrozen = true
        }
    }

    fileprivate func recordSavedDiskState(url: URL, sha256: String, sequence: UInt64?, isNonUTF8Legacy: Bool = false) {
        self.fileURL = url
        if let sequence {
            self.assignedSequence = sequence
        }
        self.lastDiskSHA256 = sha256
        self.isNonUTF8Legacy = isNonUTF8Legacy
        self.isDirty = false
    }

    fileprivate func markSnapshotRecorded(at date: Date) {
        self.lastSnapshotDate = date
    }
}

/// Hydration-aware, zero-churn folder & snapshot manager implementing Gates 1, 2, 6–9, 11, 12, 14, 21.
public final class VaultFolderController: @unchecked Sendable {
    public let rootFolderURL: URL
    public let snapshotsFolderURL: URL
    public let snapshotIntervalSeconds: TimeInterval
    private let calendar: Calendar

    public init(
        rootFolderURL: URL,
        snapshotsFolderURL: URL? = nil,
        snapshotIntervalSeconds: TimeInterval = 300,
        calendar: Calendar = .current
    ) {
        self.rootFolderURL = rootFolderURL.standardizedFileURL
        if let customSnapshots = snapshotsFolderURL {
            self.snapshotsFolderURL = customSnapshots.standardizedFileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.snapshotsFolderURL = appSupport
                .appendingPathComponent("Tockslip", isDirectory: true)
                .appendingPathComponent("snapshots", isDirectory: true)
        }
        self.snapshotIntervalSeconds = snapshotIntervalSeconds
        self.calendar = calendar
    }

    // MARK: - OWASP Canonical Vault-Boundary Symlink & Path-Traversal Guard

    public static func isStrictlyInsideVaultRoot(itemURL: URL, rootURL: URL) -> Bool {
        let canonicalRoot = rootURL.resolvingSymlinksInPath().standardizedFileURL.path
        let prefix = canonicalRoot.hasSuffix("/") ? canonicalRoot : (canonicalRoot + "/")

        // Reject symbolic links directly even before resolving target
        if (try? itemURL.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
            return false
        }

        let canonicalItem = itemURL.resolvingSymlinksInPath().standardizedFileURL.path
        return canonicalItem.hasPrefix(prefix)
    }

    /// True when `itemURL` is the directory itself or a descendant, using a trailing-slash
    /// prefix so sibling folders such as `NotesBackup` never match `Notes`.
    public static func isStandardizedItem(_ itemURL: URL, insideDirectory rootURL: URL) -> Bool {
        let root = rootURL.standardizedFileURL.path
        let prefix = root.hasSuffix("/") ? root : (root + "/")
        let item = itemURL.standardizedFileURL.path
        return item == root || item.hasPrefix(prefix)
    }

    public func resolveSafeSubfolderURL(_ relativeSubfolder: String?) throws -> URL {
        guard let rel = relativeSubfolder?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")),
              !rel.isEmpty else {
            return rootFolderURL
        }
        let segments = rel.split(separator: "/").map(String.init)
        for seg in segments {
            if seg == "." || seg == ".." || seg.hasPrefix(".") {
                throw CocoaError(.fileWriteNoPermission)
            }
        }
        let candidate = segments.reduce(rootFolderURL) { $0.appendingPathComponent($1, isDirectory: true) }
        let canonicalRoot = rootFolderURL.resolvingSymlinksInPath().standardizedFileURL.path
        let prefix = canonicalRoot.hasSuffix("/") ? canonicalRoot : (canonicalRoot + "/")
        let canonicalCandidate = candidate.resolvingSymlinksInPath().standardizedFileURL.path
        guard canonicalCandidate.hasPrefix(prefix) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        return candidate
    }

    // MARK: - Gate 14: Non-Destructive Recursive `.md` Indexing Skipping Hidden `.*` Folders & Symlinks

    public func listNotes(
        matchingQuery query: String = "",
        isCancelled: (@Sendable () -> Bool)? = nil
    ) -> [VaultNoteEntry] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: rootFolderURL,
            includingPropertiesForKeys: [
                .isDirectoryKey,
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .contentModificationDateKey,
                .creationDateKey,
                .ubiquitousItemDownloadingStatusKey
            ],
            options: [.skipsPackageDescendants]
        ) else {
            return []
        }

        var entries: [VaultNoteEntry] = []
        let canonicalRootPath = rootFolderURL.resolvingSymlinksInPath().standardizedFileURL.path

        while let itemURL = enumerator.nextObject() as? URL {
            if isCancelled?() == true {
                return []
            }

            let name = itemURL.lastPathComponent
            let itemValues = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if name.hasPrefix(".") {
                if itemValues?.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }

            if itemValues?.isSymbolicLink == true {
                // Only call skipDescendants() on directory symlinks; calling it on a file symlink
                // skips all remaining sibling files in the parent directory.
                if itemValues?.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }

            guard Self.isStrictlyInsideVaultRoot(itemURL: itemURL, rootURL: rootFolderURL) else {
                continue
            }

            guard name.lowercased().hasSuffix(".md") else { continue }
            guard let values = try? itemURL.resourceValues(forKeys: [
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .contentModificationDateKey,
                .creationDateKey,
                .ubiquitousItemDownloadingStatusKey
            ]), values.isRegularFile == true, values.isSymbolicLink != true else {
                continue
            }

            if let dlStatus = values.ubiquitousItemDownloadingStatus,
               dlStatus == .notDownloaded {
                try? fm.startDownloadingUbiquitousItem(at: itemURL)
                continue
            }

            let stdPath = itemURL.resolvingSymlinksInPath().standardizedFileURL.path
            let relPath: String
            if stdPath.hasPrefix(canonicalRootPath + "/") {
                relPath = String(stdPath.dropFirst(canonicalRootPath.count + 1))
            } else {
                relPath = name
            }

            let modDate = values.creationDate ?? values.contentModificationDate ?? Date(timeIntervalSince1970: 0)
            let comps = calendar.dateComponents([.year, .month, .day], from: modDate)
            let fallbackYMD = (comps.year ?? 1970) * 10_000 + (comps.month ?? 1) * 100 + (comps.day ?? 1)
            let parsed = TockslipCoreEngine.parseSlipFilename(name)

            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let body = try? readNoteCoordinated(at: itemURL) else { continue }
                let matched = TockslipCoreEngine.matchesBooleanQuery(
                    query: query,
                    relativeFilename: relPath,
                    fallbackDateYMD: fallbackYMD,
                    body: body
                )
                if !matched { continue }
            }

            entries.append(
                VaultNoteEntry(
                    url: itemURL.standardizedFileURL,
                    relativePath: relPath,
                    filename: name,
                    parsedSlip: parsed,
                    fallbackDateYMD: fallbackYMD,
                    fallbackTimestamp: modDate.timeIntervalSince1970
                )
            )
        }

        // Sort newest-first using parsed chronological timestamp + ascending sequence `<N>`,
        // falling back to C617.1 file timestamp for legacy non-prefixed `.md` files.
        return entries.sorted { lhs, rhs in
            switch (lhs.parsedSlip, rhs.parsedSlip) {
            case let (l?, r?):
                if l.sortTimestampKey != r.sortTimestampKey {
                    return l.sortTimestampKey > r.sortTimestampKey
                }
                if l.sequence != r.sequence {
                    return l.sequence > r.sequence
                }
                return lhs.relativePath < rhs.relativePath
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                if lhs.fallbackTimestamp != rhs.fallbackTimestamp {
                    return lhs.fallbackTimestamp > rhs.fallbackTimestamp
                }
                return lhs.relativePath < rhs.relativePath
            }
        }
    }

    // MARK: - Coordinated Read & Atomic Temp-Write + Rename

    public func readNoteResultCoordinated(at url: URL) throws -> NoteReadResult {
        guard Self.isStrictlyInsideVaultRoot(itemURL: url, rootURL: rootFolderURL) else {
            throw CocoaError(.fileReadNoPermission)
        }
        var coordError: NSError?
        var blockExecuted = false
        var readResult: Result<Data, Error> = .success(Data())
        let coordinator = NSFileCoordinator(filePresenter: nil)

        coordinator.coordinate(readingItemAt: url, options: [], error: &coordError) { readURL in
            blockExecuted = true
            do {
                readResult = .success(try Data(contentsOf: readURL))
            } catch {
                readResult = .failure(error)
            }
        }
        let rawData: Data
        if blockExecuted {
            rawData = try readResult.get()
        } else {
            // Fallback when `filecoordinationd` Mach XPC is unavailable (e.g., restricted CI/CLI sandbox).
            rawData = try Data(contentsOf: url)
        }
        let rawSHA = TockslipCoreEngine.sha256Hex(rawData)
        if let validUTF8 = String(data: rawData, encoding: .utf8) {
            return NoteReadResult(text: validUTF8, isValidUTF8: true, rawSHA256: rawSHA)
        }
        let lossyText = String(decoding: rawData, as: UTF8.self)
        return NoteReadResult(text: lossyText, isValidUTF8: false, rawSHA256: rawSHA)
    }

    public func readNoteCoordinated(at url: URL) throws -> String {
        try readNoteResultCoordinated(at: url).text
    }

    private func writeAtomicallyCoordinated(_ text: String, to destinationURL: URL) throws {
        let fm = FileManager.default
        // Fail loudly if the user's vault root folder was unmounted, moved, or deleted;
        // never silently re-create an empty directory on top of a disconnected cloud mount.
        var isRootDir: ObjCBool = false
        guard fm.fileExists(atPath: rootFolderURL.path, isDirectory: &isRootDir), isRootDir.boolValue else {
            throw CocoaError(.fileNoSuchFile)
        }

        let parentDir = destinationURL.deletingLastPathComponent()
        if parentDir.standardizedFileURL != rootFolderURL.standardizedFileURL {
            guard Self.isStrictlyInsideVaultRoot(itemURL: parentDir, rootURL: rootFolderURL) else {
                throw CocoaError(.fileWriteNoPermission)
            }
            if !fm.fileExists(atPath: parentDir.path) {
                try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
            }
        }
        guard Self.isStrictlyInsideVaultRoot(itemURL: destinationURL, rootURL: rootFolderURL) else {
            throw CocoaError(.fileWriteNoPermission)
        }

        var coordError: NSError?
        var blockExecuted = false
        var writeError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)

        coordinator.coordinate(writingItemAt: destinationURL, options: .forReplacing, error: &coordError) { targetURL in
            blockExecuted = true
            do {
                try Data(text.utf8).write(to: targetURL, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if blockExecuted {
            if let writeError { throw writeError }
            return
        }
        // Fallback POSIX atomic write + rename(2) when `filecoordinationd` XPC is isolated.
        try Data(text.utf8).write(to: destinationURL, options: .atomic)
    }

    private func allocateConflictURL(for originalURL: URL, now: Date) throws -> URL {
        let dir = originalURL.deletingLastPathComponent()
        let fm = FileManager.default
        let baseName = TockslipCoreEngine.formatConflictFilename(
            originalFilename: originalURL.lastPathComponent,
            date: now,
            calendar: calendar
        )
        let baseURL = dir.appendingPathComponent(baseName)
        if !fm.fileExists(atPath: baseURL.path) {
            return baseURL
        }
        for disambiguator in 2...999 {
            let candidateName = TockslipCoreEngine.formatConflictFilename(
                originalFilename: originalURL.lastPathComponent,
                date: now,
                calendar: calendar,
                disambiguator: disambiguator
            )
            let candidateURL = dir.appendingPathComponent(candidateName)
            if !fm.fileExists(atPath: candidateURL.path) {
                return candidateURL
            }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    @discardableResult
    public func writeEmergencySnapshot(for session: ActiveNoteSession, now: Date = Date()) -> URL? {
        guard !session.buffer.isEmpty else { return nil }
        let fm = FileManager.default
        let recoveryDir = snapshotsFolderURL.appendingPathComponent("unsaved-recovery", isDirectory: true)
        do {
            try fm.createDirectory(at: recoveryDir, withIntermediateDirectories: true)
            let stamp = Int64(now.timeIntervalSince1970 * 1000)
            var candidate = recoveryDir.appendingPathComponent("recovery_\(stamp).md")
            var suffix = 2
            while fm.fileExists(atPath: candidate.path) {
                candidate = recoveryDir.appendingPathComponent("recovery_\(stamp)_\(suffix).md")
                suffix += 1
            }
            try Data(session.buffer.utf8).write(to: candidate, options: .atomic)
            return candidate
        } catch {
            return nil
        }
    }

    // MARK: - Gates 6–9, 11, 12, 21: Lazy Persist, Auto-Slug Within Session, Conflict Fork & Snapshots

    public func saveSession(
        _ session: ActiveNoteSession,
        allowAutoSlugRename: Bool,
        now: Date = Date()
    ) throws -> SaveOutcome {
        // Gate 21: Never create empty ghost `.md` files before the first non-empty character.
        if session.fileURL == nil && session.buffer.isEmpty {
            return .emptyDraftNotPersisted
        }

        let existingNames = listAllVaultMarkdownFilenames()

        // First persistence of an ephemeral draft: lazily claim stateless `max(N) + 1`.
        if session.fileURL == nil {
            let targetDir = try resolveSafeSubfolderURL(session.targetSubfolderRelativePath)
            let line1ForInitial = allowAutoSlugRename ? session.buffer : ""
            let resolved = TockslipCoreEngine.resolveNonCollidingFilename(
                date: session.creationDate,
                calendar: calendar,
                rawLine1: line1ForInitial,
                existingFilenames: existingNames
            )
            let destURL = targetDir.appendingPathComponent(resolved.filename)
            try writeAtomicallyCoordinated(session.buffer, to: destURL)
            let digest = TockslipCoreEngine.sha256Hex(session.buffer)
            session.recordSavedDiskState(url: destURL, sha256: digest, sequence: resolved.sequence)
            try? recordRollingSnapshotIfNeeded(for: session, now: now, force: true)
            return .saved(destURL)
        }

        guard let currentURL = session.fileURL else {
            return .emptyDraftNotPersisted
        }

        let fileExistsOnDisk = FileManager.default.fileExists(atPath: currentURL.path)

        // Clean sessions never overwrite disk, never churn mtimes, and never resurrect externally deleted files.
        // Only an unfrozen initial-session auto-slug rename (when disk content is unchanged) may rename the file.
        if !session.isDirty {
            guard fileExistsOnDisk else {
                return .skippedExternalDeletion
            }
            let diskResult = try readNoteResultCoordinated(at: currentURL)
            if let expectedHash = session.lastDiskSHA256, diskResult.rawSHA256 != expectedHash {
                session.buffer = diskResult.text
                session.recordSavedDiskState(
                    url: currentURL,
                    sha256: diskResult.rawSHA256,
                    sequence: session.assignedSequence,
                    isNonUTF8Legacy: !diskResult.isValidUTF8
                )
                return .adoptedExternalChange(diskResult.text)
            }
            if allowAutoSlugRename,
               !session.isFilenameFrozen,
               let seq = session.assignedSequence {
                let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: session.creationDate)
                let desiredName = TockslipCoreEngine.formatSlipFilename(
                    year: comps.year ?? 2026,
                    month: comps.month ?? 1,
                    day: comps.day ?? 1,
                    hour24: comps.hour ?? 0,
                    minute: comps.minute ?? 0,
                    second: comps.second ?? 0,
                    sequence: seq,
                    rawLine1: session.buffer
                )
                let otherLower = Set(
                    existingNames
                        .filter { $0.lowercased() != currentURL.lastPathComponent.lowercased() }
                        .map { $0.lowercased() }
                )
                if desiredName != currentURL.lastPathComponent && !otherLower.contains(desiredName.lowercased()) {
                    let newURL = currentURL.deletingLastPathComponent().appendingPathComponent(desiredName)
                    if Self.isStrictlyInsideVaultRoot(itemURL: newURL, rootURL: rootFolderURL),
                       !FileManager.default.fileExists(atPath: newURL.path) {
                        try FileManager.default.moveItem(at: currentURL, to: newURL)
                        session.recordSavedDiskState(
                            url: newURL,
                            sha256: diskResult.rawSHA256,
                            sequence: seq,
                            isNonUTF8Legacy: !diskResult.isValidUTF8
                        )
                        try? recordRollingSnapshotIfNeeded(for: session, now: now, force: false)
                        return .renamedAndSaved(oldURL: currentURL, newURL: newURL)
                    }
                }
            }
            return .unchangedClean
        }

        // Gate 12: Verify on-disk SHA-256 before writing so external cloud edits or non-UTF-8 legacy
        // bytes are never overwritten silently. Rebind session to the conflict fork so one collision
        // creates exactly one fork rather than an unbounded storm on subsequent autosaves.
        if fileExistsOnDisk {
            if session.isNonUTF8Legacy {
                let conflictURL = try allocateConflictURL(for: currentURL, now: now)
                try writeAtomicallyCoordinated(session.buffer, to: conflictURL)
                let digest = TockslipCoreEngine.sha256Hex(session.buffer)
                session.recordSavedDiskState(url: conflictURL, sha256: digest, sequence: session.assignedSequence)
                session.freezeFilenameForFutureSessions()
                try? recordRollingSnapshotIfNeeded(for: session, now: now, force: true)
                return .conflictForked(conflictURL: conflictURL)
            }
            let diskResult = try readNoteResultCoordinated(at: currentURL)
            let currentDiskHash = diskResult.rawSHA256
            if let expectedHash = session.lastDiskSHA256, currentDiskHash != expectedHash {
                let conflictURL = try allocateConflictURL(for: currentURL, now: now)
                try writeAtomicallyCoordinated(session.buffer, to: conflictURL)
                let digest = TockslipCoreEngine.sha256Hex(session.buffer)
                session.recordSavedDiskState(url: conflictURL, sha256: digest, sequence: session.assignedSequence)
                session.freezeFilenameForFutureSessions()
                try? recordRollingSnapshotIfNeeded(for: session, now: now, force: true)
                return .conflictForked(conflictURL: conflictURL)
            }
        }

        // Gate 9: Auto-slug rename occurs ONLY while `!session.isFilenameFrozen` (initial session).
        if allowAutoSlugRename,
           !session.isFilenameFrozen,
           let seq = session.assignedSequence {
            let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: session.creationDate)
            let desiredName = TockslipCoreEngine.formatSlipFilename(
                year: comps.year ?? 2026,
                month: comps.month ?? 1,
                day: comps.day ?? 1,
                hour24: comps.hour ?? 0,
                minute: comps.minute ?? 0,
                second: comps.second ?? 0,
                sequence: seq,
                rawLine1: session.buffer
            )

            let otherLower = Set(
                existingNames
                    .filter { $0.lowercased() != currentURL.lastPathComponent.lowercased() }
                    .map { $0.lowercased() }
            )

            let newURL = currentURL.deletingLastPathComponent().appendingPathComponent(desiredName)
            if desiredName != currentURL.lastPathComponent,
               !otherLower.contains(desiredName.lowercased()),
               Self.isStrictlyInsideVaultRoot(itemURL: newURL, rootURL: rootFolderURL),
               !FileManager.default.fileExists(atPath: newURL.path) {
                try writeAtomicallyCoordinated(session.buffer, to: newURL)
                if newURL.standardizedFileURL != currentURL.standardizedFileURL {
                    try? FileManager.default.removeItem(at: currentURL)
                }
                let digest = TockslipCoreEngine.sha256Hex(session.buffer)
                session.recordSavedDiskState(url: newURL, sha256: digest, sequence: seq)
                try? recordRollingSnapshotIfNeeded(for: session, now: now, force: false)
                return .renamedAndSaved(oldURL: currentURL, newURL: newURL)
            }
        }

        try writeAtomicallyCoordinated(session.buffer, to: currentURL)
        let digest = TockslipCoreEngine.sha256Hex(session.buffer)
        session.recordSavedDiskState(url: currentURL, sha256: digest, sequence: session.assignedSequence)
        try? recordRollingSnapshotIfNeeded(for: session, now: now, force: false)
        return .saved(currentURL)
    }

    public func inspectExternalModification(for session: ActiveNoteSession) throws -> ExternalChangeOutcome {
        guard let url = session.fileURL,
              FileManager.default.fileExists(atPath: url.path) else {
            return .unchanged
        }
        let diskResult = try readNoteResultCoordinated(at: url)
        guard diskResult.rawSHA256 != session.lastDiskSHA256 else {
            return .unchanged
        }
        if !session.isDirty {
            session.buffer = diskResult.text
            session.recordSavedDiskState(
                url: url,
                sha256: diskResult.rawSHA256,
                sequence: session.assignedSequence,
                isNonUTF8Legacy: !diskResult.isValidUTF8
            )
            return .cleanHotReloaded(diskResult.text)
        }
        return .dirtyRequiresConflictFork
    }

    /// Explicit manual rename (`Cmd + R`) preserving 7-OS filename safety, vault containment,
    /// external-edit safety, and non-overwriting atomic move semantics.
    public func manualRenameSession(_ session: ActiveNoteSession, newTitleText: String) throws -> URL? {
        guard let initialURL = session.fileURL else { return nil }
        guard Self.isStrictlyInsideVaultRoot(itemURL: initialURL, rootURL: rootFolderURL) else {
            throw CocoaError(.fileWriteNoPermission)
        }

        if session.isDirty {
            _ = try saveSession(session, allowAutoSlugRename: false)
        } else if FileManager.default.fileExists(atPath: initialURL.path) {
            _ = try inspectExternalModification(for: session)
        }

        guard let currentURL = session.fileURL,
              FileManager.default.fileExists(atPath: currentURL.path) else {
            throw CocoaError(.fileNoSuchFile)
        }

        let safeSlug = TockslipCoreEngine.sanitizeLine1Slug(newTitleText)
        guard !safeSlug.isEmpty else { return currentURL }

        let targetName: String
        if let parsed = TockslipCoreEngine.parseSlipFilename(currentURL.lastPathComponent) {
            targetName = TockslipCoreEngine.formatSlipFilename(
                year: parsed.year,
                month: parsed.month,
                day: parsed.day,
                hour24: parsed.hour24,
                minute: parsed.minute,
                second: parsed.second,
                sequence: parsed.sequence,
                rawLine1: safeSlug
            )
        } else {
            targetName = "\(safeSlug).md"
        }

        let targetURL = currentURL.deletingLastPathComponent().appendingPathComponent(targetName)
        guard Self.isStrictlyInsideVaultRoot(itemURL: targetURL, rootURL: rootFolderURL) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        guard targetURL.standardizedFileURL != currentURL.standardizedFileURL else {
            return currentURL
        }
        if FileManager.default.fileExists(atPath: targetURL.path) {
            throw CocoaError(.fileWriteFileExists)
        }

        try FileManager.default.moveItem(at: currentURL, to: targetURL)
        let preservedHash = session.lastDiskSHA256 ?? TockslipCoreEngine.sha256Hex(session.buffer)
        session.recordSavedDiskState(
            url: targetURL,
            sha256: preservedHash,
            sequence: session.assignedSequence,
            isNonUTF8Legacy: session.isNonUTF8Legacy
        )
        session.freezeFilenameForFutureSessions()
        return targetURL
    }

    // MARK: - Gate 11: Safe Delete via macOS System Trash & Unsynced Rolling Snapshots

    @discardableResult
    public func moveNoteToSystemTrash(at noteURL: URL) throws -> URL? {
        guard Self.isStrictlyInsideVaultRoot(itemURL: noteURL, rootURL: rootFolderURL) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: noteURL, resultingItemURL: &resultingURL)
        return resultingURL as URL?
    }

    public func recordRollingSnapshotIfNeeded(
        for session: ActiveNoteSession,
        now: Date = Date(),
        force: Bool = false
    ) throws {
        guard let url = session.fileURL, !session.buffer.isEmpty else { return }
        if !force, let last = session.lastSnapshotDate, now.timeIntervalSince(last) < snapshotIntervalSeconds {
            return
        }

        let fm = FileManager.default
        let canonicalRootPath = rootFolderURL.resolvingSymlinksInPath().standardizedFileURL.path
        let stdPath = url.resolvingSymlinksInPath().standardizedFileURL.path
        let relPath: String
        if stdPath.hasPrefix(canonicalRootPath + "/") {
            relPath = String(stdPath.dropFirst(canonicalRootPath.count + 1))
        } else {
            relPath = url.lastPathComponent
        }
        let pathHashPrefix = String(TockslipCoreEngine.sha256Hex(relPath).prefix(10))
        let rawSlug = TockslipCoreEngine.sanitizeLine1Slug(url.deletingPathExtension().lastPathComponent)
        let bucketName = "\(rawSlug.isEmpty ? "slip" : rawSlug)-\(pathHashPrefix)"
        let bucketDir = snapshotsFolderURL.appendingPathComponent(bucketName, isDirectory: true)
        try fm.createDirectory(at: bucketDir, withIntermediateDirectories: true)

        let stamp = Int64(now.timeIntervalSince1970 * 1000)
        var snapURL = bucketDir.appendingPathComponent("snapshot_\(stamp).md")
        var collisionIndex = 2
        while fm.fileExists(atPath: snapURL.path) {
            snapURL = bucketDir.appendingPathComponent("snapshot_\(stamp)_\(collisionIndex).md")
            collisionIndex += 1
        }
        try Data(session.buffer.utf8).write(to: snapURL, options: .atomic)
        session.markSnapshotRecorded(at: now)
    }

    /// Outcome for a single Markdown note moved to another folder.
    public struct MovedNoteOutcome: Equatable, Sendable {
        public let sourceURL: URL
        public let destinationURL: URL

        public init(sourceURL: URL, destinationURL: URL) {
            self.sourceURL = sourceURL
            self.destinationURL = destinationURL
        }
    }

    /// A note that could not be moved, with the reason.
    public struct MoveNoteFailure: Sendable {
        public let sourceURL: URL
        public let error: Error

        public init(sourceURL: URL, error: Error) {
            self.sourceURL = sourceURL
            self.error = error
        }
    }

    /// Result of a batch move: every note that moved, plus every note that did not.
    public struct MoveNotesReport: Sendable {
        public let moved: [MovedNoteOutcome]
        public let failures: [MoveNoteFailure]

        public init(moved: [MovedNoteOutcome], failures: [MoveNoteFailure]) {
            self.moved = moved
            self.failures = failures
        }
    }

    /// Upper bound on `_1`, `_2`, … collision suffixes tried per note before giving up.
    static let maxMoveCollisionAttempts = 10_000

    /// Moves one or more Markdown notes to `destinationDir` anywhere on the filesystem,
    /// avoiding overwrites by appending `_1`, `_2`, … when a filename collision occurs.
    @discardableResult
    public func moveNotes(_ sourceURLs: [URL], toDestinationDirectory destinationDir: URL) throws -> [MovedNoteOutcome] {
        let report = try moveNotesReportingFailures(sourceURLs, toDestinationDirectory: destinationDir)
        if report.moved.isEmpty, let first = report.failures.first {
            throw first.error
        }
        return report.moved
    }

    /// Batch move that keeps going after a per-note failure and reports both outcomes.
    /// Every source must be a regular file strictly inside `rootFolderURL` (symlinks refused).
    public func moveNotesReportingFailures(
        _ sourceURLs: [URL],
        toDestinationDirectory destinationDir: URL
    ) throws -> MoveNotesReport {
        let fm = FileManager.default
        let stdDestDir = destinationDir.standardizedFileURL
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: stdDestDir.path, isDirectory: &isDir), isDir.boolValue else {
            throw CocoaError(.fileNoSuchFile)
        }
        let resolvedDestDir = stdDestDir.resolvingSymlinksInPath().standardizedFileURL

        var outcomes: [MovedNoteOutcome] = []
        var failures: [MoveNoteFailure] = []
        var seenSources = Set<String>()

        for rawSource in sourceURLs {
            let sourceURL = rawSource.standardizedFileURL
            guard seenSources.insert(sourceURL.path).inserted else { continue }

            guard Self.isStrictlyInsideVaultRoot(itemURL: sourceURL, rootURL: rootFolderURL) else {
                failures.append(MoveNoteFailure(sourceURL: sourceURL, error: CocoaError(.fileWriteNoPermission)))
                continue
            }
            guard let attrs = try? fm.attributesOfItem(atPath: sourceURL.path) else { continue }
            guard (attrs[.type] as? FileAttributeType) == .typeRegular else {
                failures.append(MoveNoteFailure(sourceURL: sourceURL, error: CocoaError(.fileWriteNoPermission)))
                continue
            }
            let resolvedSourceDir = sourceURL.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
            if resolvedSourceDir == resolvedDestDir {
                continue
            }

            let baseName = sourceURL.deletingPathExtension().lastPathComponent
            let ext = sourceURL.pathExtension
            var candidate = stdDestDir.appendingPathComponent(sourceURL.lastPathComponent)
            var suffix = 1
            var moved = false
            var lastError: Error = CocoaError(.fileWriteFileExists)

            while suffix <= Self.maxMoveCollisionAttempts {
                if !fm.fileExists(atPath: candidate.path) {
                    do {
                        try fm.moveItem(at: sourceURL, to: candidate)
                        moved = true
                        break
                    } catch let error as CocoaError where error.code == .fileWriteFileExists {
                        lastError = error
                    } catch {
                        lastError = error
                        break
                    }
                }
                let nextName = ext.isEmpty ? "\(baseName)_\(suffix)" : "\(baseName)_\(suffix).\(ext)"
                candidate = stdDestDir.appendingPathComponent(nextName)
                suffix += 1
            }

            if moved {
                outcomes.append(MovedNoteOutcome(sourceURL: sourceURL, destinationURL: candidate.standardizedFileURL))
            } else {
                failures.append(MoveNoteFailure(sourceURL: sourceURL, error: lastError))
            }
        }
        return MoveNotesReport(moved: outcomes, failures: failures)
    }

    private func listAllVaultMarkdownFilenames() -> [String] {
        listNotes().map(\.filename)
    }
}
