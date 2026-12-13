import Foundation
import XKit
import Dependencies
import Subprocess
import XUtils

extension ZIPCompressor: DependencyKey {
    public static let liveValue = ZIPCompressor(
        compress: { dir, progress in
            progress(nil)

            let dest = dir.deletingLastPathComponent().appendingPathComponent("app.ipa")

            #if os(Windows)
            // Neither zip nor unzip ships with Windows, but libarchive's bsdtar does
            // and writes zip: stored like `-0`, links kept like `-y`.
            let (executable, arguments): (Executable, [String]) = (windowsTar, [
                "-c", "-f", dest.path, "--format", "zip", "--options", "zip:compression=store",
                dir.lastPathComponent,
            ])
            #else
            let (executable, arguments): (Executable, [String]) = (
                .name("zip"), ["-yqru0", dest.path, dir.lastPathComponent]
            )
            #endif
            try await Subprocess.run(
                executable,
                arguments: Arguments(arguments),
                workingDirectory: FilePath(dir.deletingLastPathComponent()),
                output: .discarded,
            ).checkSuccess()

            #if os(Windows)
            // bsdtar on NTFS writes 0666 without +x; App Store Connect requires 0755 on Mach-O executables.
            try ZIPUnixPermissions.normalize(in: dest, sourceRoot: dir.deletingLastPathComponent())
            #endif

            return dest
        },
        decompress: { ipa, directory, progress in
            progress(nil)

            #if os(Windows)
            // unzip -d creates the destination; tar -C needs it to exist.
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let (executable, arguments): (Executable, [String]) = (
                windowsTar, ["-x", "-f", ipa.path, "-C", directory.path]
            )
            #else
            let (executable, arguments): (Executable, [String]) = (
                .name("unzip"), ["-q", ipa.path, "-d", directory.path]
            )
            #endif
            try await Subprocess.run(
                executable,
                arguments: Arguments(arguments),
                output: .discarded,
            ).checkSuccess()
        }
    )
}

#if os(Windows)
/// The system's tar.exe (bsdtar): Git's GNU tar, often earlier on PATH, reads `C:` as a host.
private var windowsTar: Executable {
    let systemRoot = ProcessInfo.processInfo.environment.first {
        $0.key.uppercased() == "SYSTEMROOT"
    }?.value ?? #"C:\Windows"#
    return .path(FilePath(systemRoot).appending("System32").appending("tar.exe"))
}
#endif

/// Rewrites the ZIP Central Directory in-place so entries carry standard UNIX file modes:
/// `0755` for directories, Mach-O binaries and `#!` scripts; `0644` for resources; `0120777` for symlinks.
enum ZIPUnixPermissions {
    static func normalize(in archive: URL, sourceRoot: URL) throws {
        let handle = try FileHandle(forUpdating: archive)
        defer { try? handle.close() }
        let fileSize = try handle.seekToEnd()
        guard fileSize >= 22 else { return }

        guard let (cdOffset, cdSize) = try locateCentralDirectory(in: handle, fileSize: fileSize),
              cdSize > 0, cdOffset + cdSize <= fileSize, cdSize <= UInt64(Int.max) else { return }

        try handle.seek(toOffset: cdOffset)
        guard var cd = try handle.read(upToCount: Int(cdSize)), cd.count == Int(cdSize) else { return }

        var pos = 0
        while pos + 46 <= cd.count {
            guard u32le(cd, pos) == 0x0201_4B50 else { break }
            let nameLen = Int(u16le(cd, pos + 28))
            let extraLen = Int(u16le(cd, pos + 30))
            let commentLen = Int(u16le(cd, pos + 32))
            let next = pos + 46 + nameLen + extraLen + commentLen
            guard next <= cd.count else { break }

            let name = String(decoding: cd[(cd.startIndex + pos + 46)..<(cd.startIndex + pos + 46 + nameLen)], as: UTF8.self)
            let versionMadeBy = u16le(cd, pos + 4)
            let extAttr = u32le(cd, pos + 38)
            let existingType = (extAttr >> 16) & 0o170000
            let dosAttr = extAttr & 0xFFFF

            let sourceURL = sourceRoot.appending(path: name)
            let isLink = existingType == 0o120000
                || ((try? sourceURL.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true)
            let isDir = !isLink && (name.hasSuffix("/") || existingType == 0o040000 || (dosAttr & 0x10) != 0)

            let unixMode: UInt32
            if isLink {
                unixMode = 0o120777
            } else if isDir {
                unixMode = 0o040755
            } else if isExecutablePayloadFile(sourceURL) {
                unixMode = 0o100755
            } else {
                unixMode = 0o100644
            }

            // Host OS 3 = UNIX in high byte of versionMadeBy.
            put16le((versionMadeBy & 0x00FF) | 0x0300, at: pos + 4, in: &cd)
            put32le((unixMode << 16) | (dosAttr & 0x10), at: pos + 38, in: &cd)
            pos = next
        }

        try handle.seek(toOffset: cdOffset)
        try handle.write(contentsOf: cd)
    }

    /// Reads `(entryName -> unixMode)` from an archive's Central Directory (used by tests).
    static func readUnixModes(in archive: URL) throws -> [String: UInt32] {
        let handle = try FileHandle(forReadingFrom: archive)
        defer { try? handle.close() }
        let fileSize = try handle.seekToEnd()
        guard fileSize >= 22,
              let (cdOffset, cdSize) = try locateCentralDirectory(in: handle, fileSize: fileSize),
              cdSize > 0, cdOffset + cdSize <= fileSize else { return [:] }
        try handle.seek(toOffset: cdOffset)
        guard let cd = try handle.read(upToCount: Int(cdSize)), cd.count == Int(cdSize) else { return [:] }
        var modes: [String: UInt32] = [:]
        var pos = 0
        while pos + 46 <= cd.count, u32le(cd, pos) == 0x0201_4B50 {
            let nameLen = Int(u16le(cd, pos + 28))
            let extraLen = Int(u16le(cd, pos + 30))
            let commentLen = Int(u16le(cd, pos + 32))
            let next = pos + 46 + nameLen + extraLen + commentLen
            guard next <= cd.count else { break }
            let name = String(decoding: cd[(cd.startIndex + pos + 46)..<(cd.startIndex + pos + 46 + nameLen)], as: UTF8.self)
            modes[name] = u32le(cd, pos + 38) >> 16
            pos = next
        }
        return modes
    }

    /// True if `file` starts with a Mach-O / fat-binary magic or a `#!` shebang.
    static func isExecutablePayloadFile(_ file: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4), head.count >= 2 else { return false }
        if head[head.startIndex] == 0x23, head[head.startIndex + 1] == 0x21 { return true } // "#!"
        guard head.count == 4 else { return false }
        let magic = u32le(head, 0)
        switch magic {
        case 0xFEED_FACF, 0xCFFA_EDFE, // Mach-O 64
             0xFEED_FACE, 0xCEFA_EDFE, // Mach-O 32
             0xCAFE_BABE, 0xBEBA_FECA, // Fat binary 32
             0xCAFE_BABF, 0xBFBA_FECA: // Fat binary 64
            return true
        default:
            return false
        }
    }

    private static func locateCentralDirectory(in handle: FileHandle, fileSize: UInt64) throws -> (offset: UInt64, size: UInt64)? {
        let tailLen = Int(min(fileSize, 65557))
        let tailStart = fileSize - UInt64(tailLen)
        try handle.seek(toOffset: tailStart)
        guard let tail = try handle.read(upToCount: tailLen), tail.count == tailLen else { return nil }

        var eocdPos: Int?
        for i in stride(from: tail.count - 22, through: 0, by: -1) {
            if u32le(tail, i) == 0x0605_4B50 {
                let commentLen = Int(u16le(tail, i + 20))
                if i + 22 + commentLen == tail.count {
                    eocdPos = i
                    break
                }
            }
        }
        guard let eocd = eocdPos else { return nil }
        let cdSizeRaw = u32le(tail, eocd + 12)
        let cdOffsetRaw = u32le(tail, eocd + 16)
        if cdSizeRaw != 0xFFFF_FFFF && cdOffsetRaw != 0xFFFF_FFFF {
            return (UInt64(cdOffsetRaw), UInt64(cdSizeRaw))
        }
        // ZIP64 End of Central Directory Locator sits 20 bytes before EOCD.
        guard eocd >= 20, u32le(tail, eocd - 20) == 0x0706_4B50 else { return nil }
        let zip64EOCDOffset = u64le(tail, eocd - 12)
        guard zip64EOCDOffset + 56 <= fileSize else { return nil }
        try handle.seek(toOffset: zip64EOCDOffset)
        guard let z64 = try handle.read(upToCount: 56), z64.count == 56, u32le(z64, 0) == 0x0606_4B50 else {
            return nil
        }
        return (u64le(z64, 48), u64le(z64, 40))
    }

    private static func u16le(_ data: Data, _ offset: Int) -> UInt16 {
        let b = data.startIndex + offset
        return UInt16(data[b]) | (UInt16(data[b + 1]) << 8)
    }

    private static func u32le(_ data: Data, _ offset: Int) -> UInt32 {
        let b = data.startIndex + offset
        return UInt32(data[b]) | (UInt32(data[b + 1]) << 8) | (UInt32(data[b + 2]) << 16) | (UInt32(data[b + 3]) << 24)
    }

    private static func u64le(_ data: Data, _ offset: Int) -> UInt64 {
        UInt64(u32le(data, offset)) | (UInt64(u32le(data, offset + 4)) << 32)
    }

    private static func put16le(_ value: UInt16, at offset: Int, in data: inout Data) {
        let b = data.startIndex + offset
        data[b] = UInt8(value & 0xFF)
        data[b + 1] = UInt8((value >> 8) & 0xFF)
    }

    private static func put32le(_ value: UInt32, at offset: Int, in data: inout Data) {
        let b = data.startIndex + offset
        data[b] = UInt8(value & 0xFF)
        data[b + 1] = UInt8((value >> 8) & 0xFF)
        data[b + 2] = UInt8((value >> 16) & 0xFF)
        data[b + 3] = UInt8((value >> 24) & 0xFF)
    }
}
