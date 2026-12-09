// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation

public struct SnapshotRecord: Equatable, Identifiable, Sendable {
    public var id: String { snapshotURL.path }
    public let noteBucketName: String
    public let snapshotURL: URL
    public let capturedAt: Date
    public let previewFirstLine: String
    public let byteSize: Int
}

/// Manages browsing, bounded pruning, and non-destructive restoration of unsynced
/// 5-minute rolling plain-text recovery snapshots stored in local `Application Support`.
public final class SnapshotRecoveryStore {
    public let snapshotsRootURL: URL

    public init(snapshotsRootURL: URL) {
        self.snapshotsRootURL = snapshotsRootURL.standardizedFileURL
    }

    public func listAllSnapshots() -> [SnapshotRecord] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: snapshotsRootURL.path),
              let buckets = try? fm.contentsOfDirectory(
                  at: snapshotsRootURL,
                  includingPropertiesForKeys: [.isDirectoryKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return []
        }

        var records: [SnapshotRecord] = []

        for bucketURL in buckets {
            guard (try? bucketURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                continue
            }
            let bucketName = bucketURL.lastPathComponent
            let files = (try? fm.contentsOfDirectory(
                at: bucketURL,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )) ?? []

            for fileURL in files where fileURL.pathExtension.lowercased() == "md" {
                let vals = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                let captured = Self.parseSnapshotTimestamp(from: fileURL.lastPathComponent)
                    ?? vals?.contentModificationDate
                    ?? Date(timeIntervalSince1970: 0)
                let size = vals?.fileSize ?? 0
                let rawText = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
                let firstLine = rawText
                    .split(whereSeparator: \.isNewline)
                    .first
                    .map { String($0).trimmingCharacters(in: .whitespaces) }
                    ?? "(Empty line)"

                records.append(
                    SnapshotRecord(
                        noteBucketName: bucketName,
                        snapshotURL: fileURL.standardizedFileURL,
                        capturedAt: captured,
                        previewFirstLine: firstLine.isEmpty ? "(Blank first line)" : firstLine,
                        byteSize: size
                    )
                )
            }
        }

        return records.sorted { lhs, rhs in
            if lhs.capturedAt != rhs.capturedAt {
                return lhs.capturedAt > rhs.capturedAt
            }
            return lhs.snapshotURL.path > rhs.snapshotURL.path
        }
    }

    public func readSnapshotContent(_ record: SnapshotRecord) throws -> String {
        let data = try Data(contentsOf: record.snapshotURL)
        return String(decoding: data, as: UTF8.self)
    }

    /// Non-destructively restores a snapshot as a brand-new timestamped slip inside `vaultController`
    /// so restoring never overwrites or destroys any existing note in the user's cloud folder.
    public func restoreSnapshotAsNewSlip(
        _ record: SnapshotRecord,
        into vaultController: VaultFolderController,
        restoredAt: Date = Date()
    ) throws -> URL {
        let content = try readSnapshotContent(record)
        let session = ActiveNoteSession(creationDate: restoredAt)
        session.buffer = content
        session.isDirty = true
        let outcome = try vaultController.saveSession(session, allowAutoSlugRename: true, now: restoredAt)
        session.freezeFilenameForFutureSessions()

        switch outcome {
        case .saved(let url), .renamedAndSaved(_, let url), .conflictForked(let url):
            return url
        case .emptyDraftNotPersisted, .unchangedClean, .adoptedExternalChange, .skippedExternalDeletion:
            let fallbackSession = ActiveNoteSession(creationDate: restoredAt)
            fallbackSession.buffer = "\n"
            fallbackSession.isDirty = true
            if case .saved(let url) = try vaultController.saveSession(fallbackSession, allowAutoSlugRename: false, now: restoredAt) {
                return url
            }
            throw CocoaError(.fileWriteUnknown)
        }
    }

    /// Keeps local snapshot storage bounded per note bucket without touching the user's cloud folder.
    public func pruneSnapshots(maxPerNoteBucket: Int = 50) {
        guard maxPerNoteBucket >= 1 else { return }
        let grouped = Dictionary(grouping: listAllSnapshots(), by: \.noteBucketName)
        for (_, items) in grouped where items.count > maxPerNoteBucket {
            for stale in items.dropFirst(maxPerNoteBucket) {
                try? FileManager.default.removeItem(at: stale.snapshotURL)
            }
        }
    }

    private static func parseSnapshotTimestamp(from filename: String) -> Date? {
        guard filename.hasPrefix("snapshot_"), filename.hasSuffix(".md") else { return nil }
        let stem = filename.dropFirst("snapshot_".count).dropLast(".md".count)
        let millisToken = stem.split(separator: "_").first.map(String.init) ?? String(stem)
        guard let millis = Int64(millisToken) else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(millis) / 1000.0)
    }
}
