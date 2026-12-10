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
///
/// Ownership: the running thread holds the watcher, so the handles stay open while it reads
/// them; `stop()` ends the thread, which then drops the last reference and `deinit` closes the
/// handles. The thread isn't stored, which would make a cycle that keeps the handles open forever.
private final class DirectoryWatcher: @unchecked Sendable {
    private let root: String
    private let handle: HANDLE
    private let stopEvent: HANDLE
    private var started = false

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
            throw Win32Error(code: GetLastError(), operation: "watching \(directory)")
        }
        guard let stop = CreateEventW(nil, true, false, nil) else {
            CloseHandle(opened)
            throw Win32Error(code: GetLastError(), operation: "watching \(directory)")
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
        precondition(!started, "DirectoryWatcher started twice")
        started = true
        let thread = Thread { [self] in run(onChange: onChange) }
        thread.name = "xtool.fs-watcher"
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

/// A Win32 error code (GetLastError), which isn't an errno value.
struct Win32Error: Error, CustomStringConvertible {
    var code: DWORD
    var operation: String

    var description: String {
        var buffer: UnsafeMutablePointer<WCHAR>?
        let length = withUnsafeMutablePointer(to: &buffer) { pointer in
            pointer.withMemoryRebound(to: WCHAR.self, capacity: 1) {
                FormatMessageW(
                    DWORD(FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS),
                    nil, code, 0, $0, 0, nil
                )
            }
        }
        defer { LocalFree(buffer) }
        let message = buffer.map { String(decodingCString: $0, as: UTF16.self) }?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(operation): \(length > 0 ? message ?? "" : "Win32 error") (\(code))"
    }
}
