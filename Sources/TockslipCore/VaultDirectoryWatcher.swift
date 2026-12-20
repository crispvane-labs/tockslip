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

    private struct FileSignature: Equatable {
        let inode: ino_t
        let size: off_t
        let mtimeSec: Int
        let mtimeNsec: Int
    }

    private let watchedURL: URL
    private let debounceInterval: TimeInterval
    private let pollInterval: TimeInterval
    private let maxWatchedDirectories: Int
    private let queue = DispatchQueue(label: "org.crispvane.tockslip.dirwatcher", qos: .utility)
    private let lock = NSLock()

    private var directorySources: [String: DispatchSourceFileSystemObject] = [:]
    private var activeFileURL: URL?
    private var activeFileInode: ino_t = 0
    private var activeFileSource: DispatchSourceFileSystemObject?
    private var heartbeatTimer: DispatchSourceTimer?
    private var lastActiveSignature: FileSignature?
    private var lastRootSignature: FileSignature?
    private var pendingDebounce: DispatchWorkItem?
    private var isRunning = false
    private let onChange: @Sendable () -> Void

    public init(
        url: URL,
        debounceInterval: TimeInterval = 0.05,
        pollInterval: TimeInterval = 0.35,
        maxWatchedDirectories: Int = VaultDirectoryWatcher.defaultMaxWatchedDirectories,
        onChange: @escaping @Sendable () -> Void
    ) {
        self.watchedURL = url.standardizedFileURL
        self.debounceInterval = debounceInterval
        self.pollInterval = max(0.05, pollInterval)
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
        lastRootSignature = Self.statSignature(for: watchedURL)
        lastActiveSignature = currentActive.flatMap(Self.statSignature(for:))
        lock.unlock()
        if let currentActive {
            attachActiveFileSource(for: currentActive)
        }
        startHeartbeatTimer()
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
        activeFileInode = 0
        let timer = heartbeatTimer
        heartbeatTimer = nil
        lock.unlock()

        timer?.cancel()
        for src in dirSources {
            src.cancel()
        }
        fileSource?.cancel()
    }

    /// Updates the watched active `.md` file so in-place or atomic external writes trigger hot-reload
    /// even when the parent directory's mtime does not change.
    public func setActiveFileURL(_ url: URL?) {
        let normalized = url?.standardizedFileURL
        let sig = normalized.flatMap(Self.statSignature(for:))
        lock.lock()
        let shouldAttach = isRunning
        if activeFileURL == normalized {
            lock.unlock()
            return
        }
        activeFileURL = normalized
        lastActiveSignature = sig
        let previous = activeFileSource
        activeFileSource = nil
        activeFileInode = 0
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
                    Self.discardNeverActivated(src)
                }
            }
        }
        return rootAttached
    }

    private static func statSignature(for url: URL) -> FileSignature? {
        var st = stat()
        guard stat(url.path, &st) == 0 else { return nil }
        return FileSignature(
            inode: st.st_ino,
            size: st.st_size,
            mtimeSec: st.st_mtimespec.tv_sec,
            mtimeNsec: st.st_mtimespec.tv_nsec
        )
    }

    private func startHeartbeatTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(
            deadline: .now() + pollInterval,
            repeating: pollInterval,
            leeway: .milliseconds(40)
        )
        timer.setEventHandler { [weak self] in
            self?.pollCloudProviderSignatures()
        }
        lock.lock()
        if isRunning {
            let prev = heartbeatTimer
            heartbeatTimer = timer
            lock.unlock()
            prev?.cancel()
            timer.resume()
        } else {
            lock.unlock()
            Self.discardNeverActivated(timer)
        }
    }

    private func pollCloudProviderSignatures() {
        lock.lock()
        guard isRunning else {
            lock.unlock()
            return
        }
        let targetFile = activeFileURL
        let prevActiveSig = lastActiveSignature
        let prevRootSig = lastRootSignature
        lock.unlock()

        let currentRootSig = Self.statSignature(for: watchedURL)
        let currentActiveSig = targetFile.flatMap(Self.statSignature(for:))
        var changed = false

        if currentRootSig != prevRootSig {
            lock.lock()
            lastRootSignature = currentRootSig
            lock.unlock()
            _ = syncWatchedDirectories()
            changed = true
        }

        if let targetFile, currentActiveSig != prevActiveSig {
            lock.lock()
            if activeFileURL == targetFile {
                lastActiveSignature = currentActiveSig
                changed = true
            }
            lock.unlock()
            reattachActiveFileSourceIfInodeChanged()
        }

        if changed {
            scheduleDebouncedCallback()
        }
    }

    private func reattachActiveFileSourceIfInodeChanged() {
        lock.lock()
        guard isRunning, let currentURL = activeFileURL else {
            lock.unlock()
            return
        }
        let trackedInode = activeFileInode
        lock.unlock()

        let currentInode = Self.statSignature(for: currentURL)?.inode ?? 0
        if currentInode != 0 && currentInode != trackedInode {
            attachActiveFileSource(for: currentURL)
        }
    }

    private func attachActiveFileSource(for fileURL: URL) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        let inode = Self.statSignature(for: fileURL)?.inode ?? 0
        guard let src = makeWatchSource(for: fileURL, isDirectory: false) else { return }

        lock.lock()
        if isRunning, activeFileURL == fileURL {
            let previous = activeFileSource
            activeFileSource = src
            activeFileInode = inode
            lock.unlock()
            previous?.cancel()
            src.resume()
        } else {
            lock.unlock()
            Self.discardNeverActivated(src)
        }
    }

    /// Disposes of a dispatch source that lost a start/stop race before it was ever resumed.
    ///
    /// Dispatch sources are created inactive, and a cancel handler is only delivered once the
    /// source has been activated. Cancelling a never-resumed file-system source therefore never
    /// runs the handler that closes its `O_EVTONLY` descriptor, leaking one descriptor per lost
    /// race (and keeping the watched volume busy). Cancelling first and then resuming guarantees
    /// the cancel handler runs while no event handler can fire.
    static func discardNeverActivated(_ source: DispatchSourceProtocol) {
        source.cancel()
        source.resume()
    }

    private func makeWatchSource(for url: URL, isDirectory: Bool) -> DispatchSourceFileSystemObject? {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }

        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib, .extend, .revoke],
            queue: queue
        )
        src.setEventHandler { [weak self, weak src] in
            let flags = src?.data ?? []
            self?.handleFileSystemEvent(isDirectoryEvent: isDirectory, flags: flags)
        }
        src.setCancelHandler {
            close(fd)
        }
        return src
    }

    private func handleFileSystemEvent(
        isDirectoryEvent: Bool,
        flags: DispatchSource.FileSystemEvent
    ) {
        if isDirectoryEvent {
            _ = syncWatchedDirectories()
            reattachActiveFileSourceIfInodeChanged()
        } else if flags.contains(.delete) || flags.contains(.rename) || flags.contains(.revoke) {
            // Cloud sync providers (Google Drive FileProvider, iCloud) and atomic saves replace inodes:
            // rebind onto the newly materialized inode so subsequent edits keep firing immediately.
            reattachActiveFileSourceIfInodeChanged()
        }
        scheduleDebouncedCallback()
    }

    private func scheduleDebouncedCallback() {
        let interval = debounceInterval
        let handler = onChange

        lock.lock()
        guard isRunning else {
            lock.unlock()
            return
        }
        lastRootSignature = Self.statSignature(for: watchedURL)
        if let activeURL = activeFileURL {
            lastActiveSignature = Self.statSignature(for: activeURL)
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
