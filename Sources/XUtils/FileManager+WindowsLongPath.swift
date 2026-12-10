#if os(Windows)
import Foundation
import WinSDK

// Foundation's FileManager on Windows stops at MAX_PATH (248 characters for a
// directory), can't make symbolic links without SeCreateSymbolicLinkPrivilege
// and can't touch names Win32 normalizes away (Xcode has a file ending in "."),
// while Xcode.app nests deeper than that and is full of links. These go through
// `\\?\` paths instead, which have none of those limits. Links are copied as
// links, as `copyItem` does elsewhere; creating them needs Developer Mode (or
// the privilege).

package struct WindowsFileError: Error, CustomStringConvertible {
    package let description: String

    init(_ action: String, _ url: URL, code: DWORD = GetLastError()) {
        description = "Could not \(action) '\(url.path)' (Windows error \(code))"
    }
}

extension FileManager {
    /// `\\?\C:\…` for a file URL: no MAX_PATH limit, no `.`/`..` resolution.
    package static func longPath(_ url: URL) -> String {
        var path = url.path.replacingOccurrences(of: "/", with: "\\")
        if path.hasPrefix("\\"), path.dropFirst().first?.isLetter == true {
            path.removeFirst() // "\C:\…"
        }
        while path.count > 3, path.hasSuffix("\\") { path.removeLast() }
        return path.hasPrefix(#"\\"#) ? path : #"\\?\"# + path
    }

    private static func attributes(_ url: URL) -> DWORD? {
        let attributes = longPath(url).withCString(encodedAs: UTF16.self) { GetFileAttributesW($0) }
        return attributes == INVALID_FILE_ATTRIBUTES ? nil : attributes
    }

    /// `createDirectory(at:withIntermediateDirectories: false)`.
    package func longPathCreateDirectory(at url: URL) throws {
        let created = Self.longPath(url).withCString(encodedAs: UTF16.self) { CreateDirectoryW($0, nil) }
        guard created else { throw WindowsFileError("create", url) }
    }

    /// `contentsOfDirectory(at:includingPropertiesForKeys:)`. Directory URLs
    /// have `hasDirectoryPath`; a link, even to a directory, doesn't, matching
    /// what `.isDirectoryKey` reports for it elsewhere.
    package func longPathContentsOfDirectory(at url: URL) throws -> [URL] {
        var data = WIN32_FIND_DATAW()
        let handle = (Self.longPath(url) + #"\*"#).withCString(encodedAs: UTF16.self) {
            FindFirstFileExW($0, FindExInfoBasic, &data, FindExSearchNameMatch, nil, DWORD(FIND_FIRST_EX_LARGE_FETCH))
        }
        guard let handle, handle != INVALID_HANDLE_VALUE else { throw WindowsFileError("list", url) }
        defer { FindClose(handle) }
        var children: [URL] = []
        repeat {
            let name = withUnsafeBytes(of: data.cFileName) { bytes in
                String(decoding: bytes.bindMemory(to: UInt16.self).prefix { $0 != 0 }, as: UTF16.self)
            }
            guard name != ".", name != ".." else { continue }
            let attributes = data.dwFileAttributes
            let isDirectory = attributes & DWORD(FILE_ATTRIBUTE_DIRECTORY) != 0
                && attributes & DWORD(FILE_ATTRIBUTE_REPARSE_POINT) == 0
            children.append(url.appendingPathComponent(name, isDirectory: isDirectory))
        } while FindNextFileW(handle, &data)
        let code = GetLastError()
        guard code == DWORD(ERROR_NO_MORE_FILES) else { throw WindowsFileError("list", url, code: code) }
        return children
    }

    /// Copies one file, or one link as a link. Fails if `destination` exists.
    package func longPathCopyFile(at source: URL, to destination: URL) throws {
        if let attributes = Self.attributes(source), attributes & DWORD(FILE_ATTRIBUTE_REPARSE_POINT) != 0 {
            // CopyFileExW can't make a directory link, nor any link without
            // the privilege (Developer Mode doesn't help it).
            return try Self.copyLink(
                at: source, to: destination, isDirectory: attributes & DWORD(FILE_ATTRIBUTE_DIRECTORY) != 0
            )
        }
        let copied = Self.longPath(source).withCString(encodedAs: UTF16.self) { source in
            Self.longPath(destination).withCString(encodedAs: UTF16.self) { destination in
                CopyFileExW(source, destination, nil, nil, nil, DWORD(COPY_FILE_FAIL_IF_EXISTS))
            }
        }
        guard copied else { throw WindowsFileError("copy", source) }
    }

    /// `copyItem(at:to:)`: a file, a link, or a directory tree.
    package func longPathCopyItem(at source: URL, to destination: URL) throws {
        guard let attributes = Self.attributes(source) else { throw WindowsFileError("read", source) }
        let isRealDirectory = attributes & DWORD(FILE_ATTRIBUTE_DIRECTORY) != 0
            && attributes & DWORD(FILE_ATTRIBUTE_REPARSE_POINT) == 0
        guard isRealDirectory else { return try longPathCopyFile(at: source, to: destination) }
        try longPathCreateDirectory(at: destination)
        for child in try longPathContentsOfDirectory(at: source) {
            try longPathCopyItem(at: child, to: destination.appendingPathComponent(child.lastPathComponent))
        }
    }

    /// `removeItem(at:)`: a file, a link (not what it points to), or a
    /// directory tree, read-only files included.
    package func longPathRemoveItem(at url: URL) throws {
        guard let attributes = Self.attributes(url) else { throw WindowsFileError("remove", url) }
        let isDirectory = attributes & DWORD(FILE_ATTRIBUTE_DIRECTORY) != 0
        let isLink = attributes & DWORD(FILE_ATTRIBUTE_REPARSE_POINT) != 0
        if isDirectory, !isLink {
            for child in try longPathContentsOfDirectory(at: url) {
                try longPathRemoveItem(at: child)
            }
        }
        let path = Self.longPath(url)
        if attributes & DWORD(FILE_ATTRIBUTE_READONLY) != 0 {
            _ = path.withCString(encodedAs: UTF16.self) {
                SetFileAttributesW($0, attributes & ~DWORD(FILE_ATTRIBUTE_READONLY))
            }
        }
        // A directory link is removed as a directory, a file link as a file.
        let removed = path.withCString(encodedAs: UTF16.self) {
            isDirectory ? RemoveDirectoryW($0) : DeleteFileW($0)
        }
        guard removed else { throw WindowsFileError("remove", url) }
    }

    /// Recreates a symbolic link (e.g. `swift_static/clang -> ../clang/21`)
    /// with the same, usually relative, target.
    private static func copyLink(at source: URL, to destination: URL, isDirectory: Bool) throws {
        let handle = longPath(source).withCString(encodedAs: UTF16.self) {
            CreateFileW(
                $0, 0, DWORD(FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE), nil, DWORD(OPEN_EXISTING),
                DWORD(FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_BACKUP_SEMANTICS), nil
            )
        }
        guard let handle, handle != INVALID_HANDLE_VALUE else { throw WindowsFileError("open link", source) }
        defer { CloseHandle(handle) }

        // REPARSE_DATA_BUFFER (SymbolicLinkReparseBuffer); the macros aren't imported.
        let fsctlGetReparsePoint: DWORD = 0x0009_00A8
        let reparseTagSymlink: UInt32 = 0xA000_000C
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        var returned: DWORD = 0
        let read = buffer.withUnsafeMutableBytes {
            DeviceIoControl(handle, fsctlGetReparsePoint, nil, 0, $0.baseAddress, DWORD($0.count), &returned, nil)
        }
        guard read else { throw WindowsFileError("read link", source) }
        let target: String? = buffer.withUnsafeBytes { bytes in
            func u16(_ offset: Int) -> Int { Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self)) }
            guard returned >= 20, bytes.loadUnaligned(as: UInt32.self) == reparseTagSymlink else { return nil }
            func name(offset: Int, length: Int) -> String? {
                let start = 20 + u16(offset), count = u16(length)
                guard count > 0, start + count <= Int(returned) else { return nil }
                let units = (0..<count / 2).map { bytes.loadUnaligned(fromByteOffset: start + 2 * $0, as: UInt16.self) }
                return String(decoding: units, as: UTF16.self)
            }
            // Print name ("..\clang\21", "C:\…"), else substitute name.
            return name(offset: 12, length: 14) ?? name(offset: 8, length: 10)
        }
        guard let target else { throw WindowsFileError("copy (not a symbolic link)", source, code: 0) }

        let flags = DWORD(SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE)
            | (isDirectory ? DWORD(SYMBOLIC_LINK_FLAG_DIRECTORY) : 0)
        let created = longPath(destination).withCString(encodedAs: UTF16.self) { destination in
            target.replacingOccurrences(of: "/", with: "\\").withCString(encodedAs: UTF16.self) { target in
                CreateSymbolicLinkW(destination, target, flags)
            }
        }
        guard created != 0 else {
            throw WindowsFileError("link (symbolic links need Developer Mode)", destination)
        }
    }
}
#endif
