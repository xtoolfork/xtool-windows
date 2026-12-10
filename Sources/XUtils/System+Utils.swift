import Foundation
#if os(Windows)
import WinSDK
import ucrt
#endif

#if canImport(System)
import System

public typealias FilePath = System.FilePath
public typealias FileDescriptor = System.FileDescriptor
public typealias Errno = System.Errno
#else
import SystemPackage

public typealias FilePath = SystemPackage.FilePath
public typealias FileDescriptor = SystemPackage.FileDescriptor
public typealias Errno = SystemPackage.Errno

extension URL {
    public init?(filePath: FilePath) {
        self.init(filePath: filePath.string)
    }
}

extension FilePath {
    public init?(_ url: URL) {
        guard url.isFileURL else { return nil }
        self.init(url.path)
    }
}
#endif

#if os(Windows)
/// Runs C runtime calls that should report a bad descriptor as an error (EBADF / -1) instead of
/// terminating the process: the UCRT's default invalid-parameter handler fast-fails on `_write(-1)`,
/// `_get_osfhandle(-1)` and the like. The handler is per thread, so `body` must not suspend.
package func withCRTInvalidParametersAsErrors<R>(_ body: () throws -> R) rethrows -> R {
    let previous = _set_thread_local_invalid_parameter_handler { _, _, _, _, _ in }
    defer { _set_thread_local_invalid_parameter_handler(previous) }
    return try body()
}
#endif

extension FileDescriptor {
    /// Writes every byte, waiting for capacity if the descriptor is nonblocking.
    package func writeAllWaiting(_ bytes: UnsafeRawBufferPointer) throws {
        var offset = 0
        while offset < bytes.count {
            do {
                // Swift System retries EINTR; retain the offset when a write is partial.
                #if os(Windows)
                let count = try withCRTInvalidParametersAsErrors {
                    try write(UnsafeRawBufferPointer(rebasing: bytes[offset...]))
                }
                #else
                let count = try write(UnsafeRawBufferPointer(rebasing: bytes[offset...]))
                #endif
                guard count > 0 else { throw Errno.ioError }
                offset += count
            } catch let error as Errno where error == .resourceTemporarilyUnavailable || error == .wouldBlock {
                #if os(Windows)
                // C runtime descriptors are never nonblocking on Windows.
                throw error
                #else
                var descriptor = pollfd(fd: rawValue, events: Int16(POLLOUT), revents: 0)
                while true {
                    try Task.checkCancellation()
                    // periodically wake up to check for cancellation
                    let result = poll(&descriptor, 1, 100)
                    if result > 0 { break }
                    if result == -1 {
                        let error = Errno(rawValue: errno)
                        guard error != .interrupted else { continue }
                        throw error
                    }
                }
                // Retry write to report terminal errors (including POLLERR/POLLNVAL).
                #endif
            }
        }
    }

    public enum LockMode {
        case shared
        case exclusive

        #if !os(Windows)
        fileprivate var raw: CInt {
            switch self {
            case .shared: LOCK_SH
            case .exclusive: LOCK_EX
            }
        }
        #endif
    }

    public func tryLock(mode: LockMode) throws -> Bool {
        #if os(Windows)
        // flock's equivalent: a lock on the whole file, released when the
        // handle closes (or the process exits).
        let handle = HANDLE(bitPattern: _get_osfhandle(rawValue))
        guard let handle, handle != INVALID_HANDLE_VALUE else {
            throw Errno.badFileDescriptor
        }
        var flags = DWORD(LOCKFILE_FAIL_IMMEDIATELY)
        if mode == .exclusive {
            flags |= DWORD(LOCKFILE_EXCLUSIVE_LOCK)
        }
        var overlapped = OVERLAPPED()
        if LockFileEx(handle, flags, 0, DWORD.max, DWORD.max, &overlapped) {
            return true
        }
        let error = GetLastError()
        if error == DWORD(ERROR_LOCK_VIOLATION) || error == DWORD(ERROR_IO_PENDING) {
            return false
        }
        throw Errno.ioError
        #else
        if flock(rawValue, mode.raw | LOCK_NB) == 0 {
            return true
        }
        let err = errno
        if err == EWOULDBLOCK {
            return false
        }
        throw Errno(rawValue: err)
        #endif
    }
}
