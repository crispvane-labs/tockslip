// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// Coalesced `DispatchSourceFileSystemObject` watcher observing external cloud-drive
/// (*iCloud Drive*, *Google Drive*, *OneDrive*, *Dropbox*) directory and open-file events.
public final class VaultDirectoryWatcher {
    private let watchedURL: URL
    private let debounceInterval: TimeInterval
    private let queue = DispatchQueue(label: "org.crispvane.tockslip.dirwatcher", qos: .utility)
    private var fileDescriptor: Int32 = -1
    private var source: DispatchSourceFileSystemObject?
    private var pendingDebounce: DispatchWorkItem?
    private let onChange: @Sendable () -> Void

    public init(
        url: URL,
        debounceInterval: TimeInterval = 0.20,
        onChange: @escaping @Sendable () -> Void
    ) {
        self.watchedURL = url.standardizedFileURL
        self.debounceInterval = debounceInterval
        self.onChange = onChange
    }

    deinit {
        stop()
    }

    @discardableResult
    public func start() -> Bool {
        stop()
        let fd = open(watchedURL.path, O_EVTONLY)
        guard fd >= 0 else { return false }
        fileDescriptor = fd

        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib, .extend],
            queue: queue
        )
        let interval = debounceInterval
        let handler = onChange

        src.setEventHandler { [weak self] in
            guard let self else { return }
            self.pendingDebounce?.cancel()
            let item = DispatchWorkItem {
                handler()
            }
            self.pendingDebounce = item
            self.queue.asyncAfter(deadline: .now() + interval, execute: item)
        }

        src.setCancelHandler {
            close(fd)
        }

        source = src
        src.resume()
        return true
    }

    public func stop() {
        pendingDebounce?.cancel()
        pendingDebounce = nil
        if let src = source {
            source = nil
            src.cancel()
            fileDescriptor = -1
        } else if fileDescriptor >= 0 {
            close(fileDescriptor)
            fileDescriptor = -1
        }
    }
}
