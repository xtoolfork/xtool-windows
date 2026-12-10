import Foundation
import SystemPackage
import libunxip

/// Xcode's iOS developer disk image (DDI): what CoreDevice mounts on an iOS 17+
/// device to debug it. Kept in the SDK unpacked, in the layout the mounting
/// code wants (`Restore/BuildManifest.plist`, the cryptex images and their
/// trust caches, plus `version.plist`), so no host needs `hdiutil`.
enum DeveloperDiskImages {
    /// Where an SDK bundle keeps the iOS DDI.
    static let iOSPath = "DeveloperDiskImages/iOS"

    /// The disk image inside Xcode, newest layout first.
    private enum Source {
        /// Xcode 26+: installed on first launch from this package.
        static let package = "Contents/Resources/Packages/XcodeSystemResources.pkg"
        static let packageMember = "Library/Developer/CoreDevice/CandidateDDIs/iOS_DDI.dmg"
        /// Earlier Xcodes ship the image in the app itself.
        static let bundled = "Contents/Resources/CoreDeviceDDIs/iOS_DDI.dmg"
    }

    struct Error: Swift.Error, CustomStringConvertible {
        var description: String
    }

    /// Unpacks the iOS DDI of the Xcode at `appDir` into `destination`.
    /// Returns false if this Xcode has none.
    static func install(fromXcode appDir: URL, to destination: URL) async throws -> Bool {
        let image: [UInt8]
        let package = appDir.appendingPathComponent(Source.package)
        let bundled = appDir.appendingPathComponent(Source.bundled)
        if FileManager.default.fileExists(atPath: package.path) {
            guard let member = try await readMember(Source.packageMember, ofPackage: package) else { return false }
            image = member
        } else if FileManager.default.fileExists(atPath: bundled.path) {
            image = Array(try Data(contentsOf: bundled))
        } else {
            return false
        }

        let volume = try HFSPlusVolume(UDIFImage.contents(of: image))
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try volume.extractFiles(to: destination)
        return true
    }

    /// A file from an installer package's payload (xar → pbzx → cpio, like a xip).
    private static func readMember(_ name: String, ofPackage package: URL) async throws -> [UInt8]? {
        let fd = try FileDescriptor.open(FilePath(package.path), .readOnly)
        defer { try? fd.close() }
        let chunks = XIP.transform(DataReader(data: DataReader.data(readingFrom: fd.rawValue)), member: "Payload", options: nil)
        var found: [UInt8]?
        // read to the end: unxip's tasks don't expect to be abandoned
        for try await file in Chunks.transform(chunks, options: nil) {
            let path = file.name.hasPrefix("./") ? String(file.name.dropFirst(2)) : file.name
            if path == name, file.type == .regular {
                found = Array(file.data.joined())
            }
        }
        return found
    }
}

/// The partition data of an Apple disk image (UDIF), as one flat byte array.
private enum UDIFImage {
    static func contents(of dmg: [UInt8]) throws -> [UInt8] {
        guard dmg.count >= 512 else { throw DeveloperDiskImages.Error(description: "disk image too short") }
        let trailer = dmg.count - 512
        guard dmg[trailer..<trailer + 4].elementsEqual("koly".utf8) else {
            throw DeveloperDiskImages.Error(description: "not a UDIF disk image")
        }
        let dataFork = Int(dmg.bigEndian(UInt64.self, at: trailer + 0x18))
        let xmlOffset = Int(dmg.bigEndian(UInt64.self, at: trailer + 0xD8))
        let xmlLength = Int(dmg.bigEndian(UInt64.self, at: trailer + 0xE0))
        guard xmlOffset + xmlLength <= dmg.count,
              let plist = try PropertyListSerialization.propertyList(
                  from: Data(dmg[xmlOffset..<xmlOffset + xmlLength]), format: nil
              ) as? [String: Any],
              let partitions = (plist["resource-fork"] as? [String: Any])?["blkx"] as? [[String: Any]]
        else {
            throw DeveloperDiskImages.Error(description: "disk image has no block map")
        }

        var image = [UInt8]()
        for partition in partitions {
            guard let map = (partition["Data"] as? Data).map(Array.init), map.count >= 204,
                  map[0..<4].elementsEqual("mish".utf8)
            else {
                throw DeveloperDiskImages.Error(description: "bad block map in disk image")
            }
            let firstSector = Int(map.bigEndian(UInt64.self, at: 8))
            let chunkCount = Int(map.bigEndian(UInt32.self, at: 200))
            for index in 0..<chunkCount {
                let entry = 204 + 40 * index
                let type = map.bigEndian(UInt32.self, at: entry)
                let start = (firstSector + Int(map.bigEndian(UInt64.self, at: entry + 8))) * 512
                let length = Int(map.bigEndian(UInt64.self, at: entry + 16)) * 512
                let offset = dataFork + Int(map.bigEndian(UInt64.self, at: entry + 24))
                let stored = Int(map.bigEndian(UInt64.self, at: entry + 32))
                if image.count < start + length {
                    image += [UInt8](repeating: 0, count: start + length - image.count)
                }
                switch type {
                case 0xFFFF_FFFF, 0x7FFF_FFFE: // end, comment
                    continue
                case 0, 2: // zeroes, free space
                    continue
                case 1: // raw
                    image.replaceSubrange(start..<start + stored, with: dmg[offset..<offset + stored])
                case 0x8000_0005: // zlib
                    let chunk = try DefaultDecompressor.Zlib.decompress(
                        data: Array(dmg[offset..<offset + stored]), decompressedSize: length
                    )
                    image.replaceSubrange(start..<start + length, with: chunk)
                default:
                    throw DeveloperDiskImages.Error(
                        description: "disk image uses an unsupported compression (0x\(String(type, radix: 16)))"
                    )
                }
            }
        }
        return image
    }
}

/// Just enough HFS+ to copy plain files out of a small, read-only volume.
private struct HFSPlusVolume {
    private struct Fork {
        var size: Int
        var extents: [(start: Int, count: Int)]
    }

    private let image: [UInt8]
    private let blockSize: Int

    init(_ image: [UInt8]) throws {
        guard image.count >= 1536, image[1024..<1026].elementsEqual("H+".utf8) else {
            throw DeveloperDiskImages.Error(description: "developer disk image is not an HFS+ volume")
        }
        self.image = image
        self.blockSize = Int(image.bigEndian(UInt32.self, at: 1024 + 40))
    }

    private func fork(at offset: Int, in bytes: [UInt8]) -> Fork {
        Fork(
            size: Int(bytes.bigEndian(UInt64.self, at: offset)),
            extents: (0..<8).map { index in
                (
                    Int(bytes.bigEndian(UInt32.self, at: offset + 16 + 8 * index)),
                    Int(bytes.bigEndian(UInt32.self, at: offset + 20 + 8 * index))
                )
            }.filter { $0.1 > 0 }
        )
    }

    private func read(_ fork: Fork) throws -> [UInt8] {
        var bytes = [UInt8]()
        bytes.reserveCapacity(fork.size)
        for extent in fork.extents {
            let start = extent.start * blockSize
            let end = start + extent.count * blockSize
            guard end <= image.count else {
                throw DeveloperDiskImages.Error(description: "HFS+ extent beyond the end of the volume")
            }
            bytes += image[start..<end]
        }
        guard bytes.count >= fork.size else {
            // the rest would be in the extents overflow file, which a DDI never needs
            throw DeveloperDiskImages.Error(description: "fragmented file in developer disk image")
        }
        return Array(bytes.prefix(fork.size))
    }

    /// Writes every file under the volume's root folder to `destination`,
    /// keeping their paths but not the root folder's name.
    func extractFiles(to destination: URL) throws {
        let catalog = try read(fork(at: 1024 + 272, in: image))
        let nodeSize = Int(catalog.bigEndian(UInt16.self, at: 14 + 18))
        var node = Int(catalog.bigEndian(UInt32.self, at: 14 + 10)) // first leaf

        var folders: [UInt32: (parent: UInt32, name: String)] = [:]
        var files: [(parent: UInt32, name: String, fork: Fork)] = []
        while node != 0 {
            let base = node * nodeSize
            let next = Int(catalog.bigEndian(UInt32.self, at: base))
            let count = Int(catalog.bigEndian(UInt16.self, at: base + 10))
            for index in 0..<count {
                let record = base + Int(catalog.bigEndian(UInt16.self, at: base + nodeSize - 2 * (index + 1)))
                let keyLength = Int(catalog.bigEndian(UInt16.self, at: record))
                let parent = catalog.bigEndian(UInt32.self, at: record + 2)
                let nameLength = Int(catalog.bigEndian(UInt16.self, at: record + 6))
                let name = String(decoding: (0..<nameLength).map {
                    catalog.bigEndian(UInt16.self, at: record + 8 + 2 * $0)
                }, as: UTF16.self)
                var data = record + 2 + keyLength
                data += data % 2
                switch catalog.bigEndian(UInt16.self, at: data) {
                case 1: // folder
                    folders[catalog.bigEndian(UInt32.self, at: data + 8)] = (parent, name)
                case 2: // file
                    let ownerFlags = catalog[data + 32 + 9]
                    if ownerFlags & 0x20 != 0 { // UF_COMPRESSED
                        throw DeveloperDiskImages.Error(description: "compressed file in developer disk image: \(name)")
                    }
                    files.append((parent, name, fork(at: data + 88, in: catalog)))
                default: // threads
                    break
                }
            }
            node = next
        }

        let root: UInt32 = 2
        for file in files where !file.name.hasPrefix(".") {
            var components = [file.name]
            var folder = file.parent
            while folder != root {
                guard let entry = folders[folder] else { break }
                components.insert(entry.name, at: 0)
                folder = entry.parent
            }
            // outside the root folder (e.g. the hidden metadata folders), or hidden
            guard folder == root, !components.contains(where: { $0.hasPrefix(".") || $0.hasPrefix("\0") }) else {
                continue
            }
            let target = components.reduce(destination) { $0.appendingPathComponent($1) }
            try FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data(read(file.fork)).write(to: target)
        }
    }
}

private extension Array where Element == UInt8 {
    func bigEndian<T: FixedWidthInteger>(_: T.Type, at offset: Int) -> T {
        var value: T = 0
        for byte in self[offset..<offset + MemoryLayout<T>.size] {
            value = value << 8 | T(byte)
        }
        return value
    }
}
