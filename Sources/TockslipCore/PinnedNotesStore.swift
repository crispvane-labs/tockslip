// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Persistent local store of pinned Markdown note relative paths, scoped per vault folder.
/// Strictly offline and stored in local `UserDefaults` with zero network access or PII.
///
/// Thread safety: the class is `@unchecked Sendable`, so every read and write of the in-memory
/// map is serialised by `lock` (the sidebar filter can run while a pin is being changed).
public final class PinnedNotesStore: @unchecked Sendable {
    public static let defaultsKey = "org.crispvane.tockslip.pinnedNotes.v1"

    private let defaults: UserDefaults
    private let key: String
    private let lock = NSLock()
    private var pinnedByVault: [String: Set<String>]

    public init(defaults: UserDefaults = .standard, storageKey: String = PinnedNotesStore.defaultsKey) {
        self.defaults = defaults
        self.key = storageKey
        self.pinnedByVault = Self.load(from: defaults, key: storageKey)
    }

    public func isPinned(relativePath: String, inVaultRoot vaultRootURL: URL) -> Bool {
        let vaultKey = Self.normalizeVaultKey(vaultRootURL)
        lock.lock()
        defer { lock.unlock() }
        return pinnedByVault[vaultKey]?.contains(Self.normalizeRelativePath(relativePath)) == true
    }

    public func pin(relativePath: String, inVaultRoot vaultRootURL: URL) {
        pinMany(relativePaths: [relativePath], inVaultRoot: vaultRootURL)
    }

    public func pinMany(relativePaths: [String], inVaultRoot vaultRootURL: URL) {
        guard !relativePaths.isEmpty else { return }
        let vaultKey = Self.normalizeVaultKey(vaultRootURL)
        lock.lock()
        defer { lock.unlock() }
        var set = pinnedByVault[vaultKey] ?? []
        for path in relativePaths {
            set.insert(Self.normalizeRelativePath(path))
        }
        pinnedByVault[vaultKey] = set
        persist()
    }

    public func unpin(relativePath: String, inVaultRoot vaultRootURL: URL) {
        unpinMany(relativePaths: [relativePath], inVaultRoot: vaultRootURL)
    }

    public func unpinMany(relativePaths: [String], inVaultRoot vaultRootURL: URL) {
        guard !relativePaths.isEmpty else { return }
        let vaultKey = Self.normalizeVaultKey(vaultRootURL)
        lock.lock()
        defer { lock.unlock() }
        guard var set = pinnedByVault[vaultKey] else { return }
        for path in relativePaths {
            set.remove(Self.normalizeRelativePath(path))
        }
        if set.isEmpty {
            pinnedByVault.removeValue(forKey: vaultKey)
        } else {
            pinnedByVault[vaultKey] = set
        }
        persist()
    }

    public func updatePath(from oldRelativePath: String, to newRelativePath: String, inVaultRoot vaultRootURL: URL) {
        let oldNorm = Self.normalizeRelativePath(oldRelativePath)
        let newNorm = Self.normalizeRelativePath(newRelativePath)
        guard oldNorm != newNorm else { return }
        let vaultKey = Self.normalizeVaultKey(vaultRootURL)
        lock.lock()
        defer { lock.unlock() }
        guard var set = pinnedByVault[vaultKey], set.remove(oldNorm) != nil else { return }
        set.insert(newNorm)
        pinnedByVault[vaultKey] = set
        persist()
    }

    public func pinnedPaths(inVaultRoot vaultRootURL: URL) -> Set<String> {
        let vaultKey = Self.normalizeVaultKey(vaultRootURL)
        lock.lock()
        defer { lock.unlock() }
        return pinnedByVault[vaultKey] ?? []
    }

    public func filterPinned(_ entries: [VaultNoteEntry], inVaultRoot vaultRootURL: URL) -> [VaultNoteEntry] {
        let pinned = pinnedPaths(inVaultRoot: vaultRootURL)
        guard !pinned.isEmpty else { return [] }
        return entries.filter { pinned.contains(Self.normalizeRelativePath($0.relativePath)) }
    }

    private static func normalizeVaultKey(_ url: URL) -> String {
        url.standardizedFileURL.path
    }

    // Swift `String` equality and hashing are canonical-equivalence aware, so NFC and NFD spellings
    // of the same filename (as different sync clients produce) already match here.
    private static func normalizeRelativePath(_ path: String) -> String {
        path.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Must be called with `lock` held.
    private func persist() {
        let serializable = pinnedByVault.mapValues { Array($0).sorted() }
        if let data = try? JSONEncoder().encode(serializable) {
            defaults.set(data, forKey: key)
        }
    }

    private static func load(from defaults: UserDefaults, key: String) -> [String: Set<String>] {
        guard let data = defaults.data(forKey: key),
              let raw = try? JSONDecoder().decode([String: [String]].self, from: data) else {
            return [:]
        }
        return raw.mapValues { Set($0) }
    }
}
