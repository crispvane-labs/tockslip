// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// Coalesced, lock-safe `DispatchSourceFileSystemObject` watcher observing the vault root,
/// visible subfolders (capped at `maxWatchedDirectories` to bound file descriptor usage),
/// and the currently open `.md` note for in-place external edits from cloud drives
/// (*iCloud Drive*, *Google Drive*, *OneDrive*, *Dropbox*).
public final class VaultDirectoryWatcher: @unchecked Sendable {
    public static let defaultMaxWatchedDirectories = 256

    private let watchedURL: URL
    private let debounceInterval: TimeInterval
    private let maxWatchedDirectories: Int
    private let queue = DispatchQueue(label: "org.crispvane.tockslip.dirwatcher", qos: .utility)
    private let lock = NSLock()

    private var directorySources: [String: DispatchSourceFileSystemObject] = [:]
    private var activeFileURL: URL?
    private var activeFileSource: DispatchSourceFileSystemObject?
    private var pendingDebounce: DispatchWorkItem?
    private var isRunning = false
    private let onChange: @Sendable () -> Void

    public init(
        url: URL,
        debounceInterval: TimeInterval = 0.20,
        maxWatchedDirectories: Int = VaultDirectoryWatcher.defaultMaxWatchedDirectories,
        onChange: @escaping @Sendable () -> Void
    ) {
        self.watchedURL = url.standardizedFileURL
        self.debounceInterval = debounceInterval
        self.maxWatchedDirectories = max(1, maxWatchedDirectories)
        self.onChange = onChange
    }

    deinit {
        stop()
    }

    @discardableResult
    public func start() -> Bool {
        stop()
        lock.lock()
        isRunning = true
        lock.unlock()

        let rootWatched = syncWatchedDirectories()
        if !rootWatched {
            stop()
            return false
        }

        lock.lock()
        let currentActive = activeFileURL
        lock.unlock()
        if let currentActive {
            attachActiveFileSource(for: currentActive)
        }
        return true
    }

    public func stop() {
        lock.lock()
        isRunning = false
        pendingDebounce?.cancel()
        pendingDebounce = nil
        let dirSources = Array(directorySources.values)
        directorySources.removeAll()
        let fileSource = activeFileSource
        activeFileSource = nil
        lock.unlock()

        for src in dirSources {
            src.cancel()
        }
        fileSource?.cancel()
    }

    /// Updates the watched active `.md` file so in-place external writes trigger hot-reload
    /// even when the parent directory's mtime does not change.
    public func setActiveFileURL(_ url: URL?) {
        let normalized = url?.standardizedFileURL
        lock.lock()
        let shouldAttach = isRunning
        if activeFileURL == normalized {
            lock.unlock()
            return
        }
        activeFileURL = normalized
        let previous = activeFileSource
        activeFileSource = nil
        lock.unlock()

        previous?.cancel()
        if shouldAttach, let normalized {
            attachActiveFileSource(for: normalized)
        }
    }

    public var watchedDirectoryCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return directorySources.count
    }

    private func discoverVisibleDirectories() -> [URL] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: watchedURL.path, isDirectory: &isDir), isDir.boolValue else {
            return []
        }

        var dirs: [URL] = [watchedURL]
        guard let enumerator = fm.enumerator(
            at: watchedURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsPackageDescendants]
        ) else {
            return dirs
        }

        while dirs.count < maxWatchedDirectories, let itemURL = enumerator.nextObject() as? URL {
            let name = itemURL.lastPathComponent
            let vals = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if name.hasPrefix(".") {
                if vals?.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            if vals?.isSymbolicLink == true {
                if vals?.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            if vals?.isDirectory == true,
               VaultFolderController.isStrictlyInsideVaultRoot(itemURL: itemURL, rootURL: watchedURL) {
                dirs.append(itemURL.standardizedFileURL)
            }
        }
        return dirs
    }

    @discardableResult
    private func syncWatchedDirectories() -> Bool {
        let desiredDirs = discoverVisibleDirectories()
        guard !desiredDirs.isEmpty else { return false }
        let desiredPaths = Set(desiredDirs.map(\.path))

        lock.lock()
        let running = isRunning
        let staleKeys = directorySources.keys.filter { !desiredPaths.contains($0) }
        var removedSources: [DispatchSourceFileSystemObject] = []
        for key in staleKeys {
            if let src = directorySources.removeValue(forKey: key) {
                removedSources.append(src)
            }
        }
        let existingKeys = Set(directorySources.keys)
        lock.unlock()

        for src in removedSources {
            src.cancel()
        }
        guard running else { return false }

        var rootAttached = existingKeys.contains(watchedURL.path)
        for dirURL in desiredDirs where !existingKeys.contains(dirURL.path) {
            if let src = makeWatchSource(for: dirURL, isDirectory: true) {
                lock.lock()
                if isRunning {
                    directorySources[dirURL.path] = src
                    if dirURL.path == watchedURL.path {
                        rootAttached = true
                    }
                    lock.unlock()
                    src.resume()
                } else {
                    lock.unlock()
                    src.cancel()
                }
            }
        }
        return rootAttached
    }

    private func attachActiveFileSource(for fileURL: URL) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        guard let src = makeWatchSource(for: fileURL, isDirectory: false) else { return }

        lock.lock()
        if isRunning, activeFileURL == fileURL {
            let previous = activeFileSource
            activeFileSource = src
            lock.unlock()
            previous?.cancel()
            src.resume()
        } else {
            lock.unlock()
            src.cancel()
        }
    }

    private func makeWatchSource(for url: URL, isDirectory: Bool) -> DispatchSourceFileSystemObject? {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }

        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib, .extend],
            queue: queue
        )
        src.setEventHandler { [weak self] in
            self?.handleFileSystemEvent(isDirectoryEvent: isDirectory)
        }
        src.setCancelHandler {
            close(fd)
        }
        return src
    }

    private func handleFileSystemEvent(isDirectoryEvent: Bool) {
        if isDirectoryEvent {
            _ = syncWatchedDirectories()
        }

        let interval = debounceInterval
        let handler = onChange

        lock.lock()
        guard isRunning else {
            lock.unlock()
            return
        }
        pendingDebounce?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let stillRunning = self.isRunning
            self.lock.unlock()
            if stillRunning {
                handler()
            }
        }
        pendingDebounce = item
        lock.unlock()

        queue.asyncAfter(deadline: .now() + interval, execute: item)
    }
}
