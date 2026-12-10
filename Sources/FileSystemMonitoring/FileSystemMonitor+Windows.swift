#if os(Windows)

import Foundation
import Dependencies
import WinSDK
import XUtils

extension FileSystemMonitor: DependencyKey {
    /// ReadDirectoryChangesW over the whole tree (like FSEvents on macOS),
    /// yielding the absolute path of each changed file.
    public static let liveValue = FileSystemMonitor { directory in
        let watcher = try DirectoryWatcher(directory: directory.string)
        let (events, continuation) = AsyncStream<FileSystemChangeEvent>.makeStream()
        watcher.start { continuation.yield(FileSystemChangeEvent(file: FilePath($0))) }
        continuation.onTermination = { _ in watcher.stop() }
        return FileSystemEvents {
            _ = watcher
            return events.makeAsyncIterator()
        }
    }
}

/// Watches a directory tree on a thread of its own until stopped.
private final class DirectoryWatcher: @unchecked Sendable {
    private let root: String
    private let handle: HANDLE
    private let stopEvent: HANDLE
    private var thread: Thread?

    init(directory: String) throws {
        root = directory.replacingOccurrences(of: "/", with: "\\")
        let opened = root.withCString(encodedAs: UTF16.self) { path in
            CreateFileW(
                path,
                DWORD(FILE_LIST_DIRECTORY),
                DWORD(FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE),
                nil,
                DWORD(OPEN_EXISTING),
                // a directory handle, for overlapped (cancellable) reads
                DWORD(FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OVERLAPPED),
                nil
            )
        }
        guard let opened, opened != INVALID_HANDLE_VALUE else {
            throw Errno(rawValue: CInt(GetLastError()))
        }
        guard let stop = CreateEventW(nil, true, false, nil) else {
            CloseHandle(opened)
            throw Errno(rawValue: CInt(GetLastError()))
        }
        handle = opened
        stopEvent = stop
    }

    deinit {
        stop()
        CloseHandle(handle)
        CloseHandle(stopEvent)
    }

    func start(onChange: @escaping @Sendable (String) -> Void) {
        let thread = Thread { [self] in run(onChange: onChange) }
        thread.name = "xtool.fs-watcher"
        self.thread = thread
        thread.start()
    }

    func stop() {
        SetEvent(stopEvent)
    }

    private func run(onChange: @Sendable (String) -> Void) {
        let size = 64 * 1024
        // DWORD-aligned, as ReadDirectoryChangesW requires
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<DWORD>.alignment)
        defer { buffer.deallocate() }
        guard let ioEvent = CreateEventW(nil, true, false, nil) else { return }
        defer { CloseHandle(ioEvent) }
        let filter = DWORD(
            FILE_NOTIFY_CHANGE_FILE_NAME | FILE_NOTIFY_CHANGE_DIR_NAME
                | FILE_NOTIFY_CHANGE_LAST_WRITE | FILE_NOTIFY_CHANGE_SIZE | FILE_NOTIFY_CHANGE_CREATION
        )

        while true {
            var overlapped = OVERLAPPED()
            overlapped.hEvent = ioEvent
            ResetEvent(ioEvent)
            guard ReadDirectoryChangesW(handle, buffer, DWORD(size), true, filter, nil, &overlapped, nil) else {
                return
            }
            var waitHandles: [HANDLE?] = [ioEvent, stopEvent]
            let woke = WaitForMultipleObjects(2, &waitHandles, false, INFINITE)
            if woke != WAIT_OBJECT_0 {
                // stopped (or failed): cancel the read and wait for it to end
                CancelIoEx(handle, &overlapped)
                var ignored: DWORD = 0
                _ = GetOverlappedResult(handle, &overlapped, &ignored, true)
                return
            }
            var transferred: DWORD = 0
            guard GetOverlappedResult(handle, &overlapped, &transferred, false) else { return }
            if transferred == 0 {
                // the buffer overflowed: changes were lost; report the root
                onChange(root)
                continue
            }
            var offset = 0
            while true {
                let info = (buffer + offset).assumingMemoryBound(to: FILE_NOTIFY_INFORMATION.self)
                let nameLength = Int(info.pointee.FileNameLength) / MemoryLayout<WCHAR>.size
                let name = withUnsafePointer(to: &info.pointee.FileName) { first in
                    first.withMemoryRebound(to: WCHAR.self, capacity: nameLength) {
                        String(decoding: UnsafeBufferPointer(start: $0, count: nameLength), as: UTF16.self)
                    }
                }
                onChange(root + "\\" + name)
                guard info.pointee.NextEntryOffset != 0 else { break }
                offset += Int(info.pointee.NextEntryOffset)
            }
        }
    }
}

#endif
