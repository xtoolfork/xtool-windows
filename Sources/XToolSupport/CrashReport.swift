import Foundation
import Subprocess
import SystemPackage

/// An iOS crash report (`.ips`, iOS 15+): a JSON header line, then a JSON body.
struct CrashReport {
    struct Header: Decodable {
        var app_name: String?
        var name: String?
        var bundleID: String?
        var app_version: String?
        var os_version: String?
        var timestamp: String?
        var bug_type: String?
    }

    struct Body: Decodable {
        struct Exception: Decodable {
            var type: String?
            var signal: String?
            var subtype: String?
        }
        struct Thread: Decodable {
            var triggered: Bool?
            var name: String?
            var queue: String?
            var frames: [Frame]
        }
        struct Frame: Decodable {
            var imageOffset: UInt64
            var imageIndex: Int
            var symbol: String?
            var symbolLocation: UInt64?
            var sourceFile: String?
            var sourceLine: Int?
        }
        struct Image: Decodable {
            var name: String?
            var path: String?
            var uuid: String?
            var base: UInt64?
        }

        var exception: Exception?
        var faultingThread: Int?
        var threads: [Thread]?
        var usedImages: [Image]?
        /// Application-specific info, e.g. the Swift fatalError message.
        var asi: [String: [String]]?
    }

    var header: Header
    var body: Body?

    init(_ data: Data) throws {
        let text = String(decoding: data, as: UTF8.self)
        guard let newline = text.firstIndex(of: "\n") else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let decoder = JSONDecoder()
        header = try decoder.decode(Header.self, from: Data(text[..<newline].utf8))
        body = try? decoder.decode(Body.self, from: Data(text[text.index(after: newline)...].utf8))
    }

    /// "27.2.1" and "24B156" from "iPhone OS 27.2.1 (24B156)".
    var osVersion: (version: String, build: String)? {
        guard let os = header.os_version,
              let open = os.lastIndex(of: "("), let close = os.lastIndex(of: ")"), open < close else { return nil }
        let build = String(os[os.index(after: open)..<close])
        guard let version = os[..<open].split(separator: " ").last else { return nil }
        return (String(version), build)
    }

    /// One resolved frame.
    struct Line {
        var index: Int
        var image: String
        var function: String?
        var location: String?
    }

    /// The report as text, with frames resolved through `resolve` (image index, offsets) where the
    /// report itself has no symbol.
    func render(allThreads: Bool, resolved: [Int: [UInt64: (function: String?, location: String?)]]) -> String {
        var out: [String] = []
        let app = header.app_name ?? header.name ?? "?"
        var title = app
        if let version = header.app_version { title += " \(version)" }
        if let bundle = header.bundleID { title += " (\(bundle))" }
        out.append(title)
        out.append([header.os_version, header.timestamp].compactMap { $0 }.joined(separator: ", "))
        guard let body else {
            out.append("(report type \(header.bug_type ?? "?") has no backtrace)")
            return out.joined(separator: "\n")
        }
        if let exception = body.exception {
            out.append([exception.type, exception.signal.map { "(\($0))" }, exception.subtype]
                .compactMap { $0 }.joined(separator: " "))
        }
        for message in (body.asi ?? [:]).values.flatMap({ $0 }) {
            out.append(message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let images = body.usedImages ?? []
        for (number, thread) in (body.threads ?? []).enumerated() {
            let crashed = thread.triggered == true || number == body.faultingThread
            guard allThreads || crashed else { continue }
            out.append("")
            let label = thread.queue ?? thread.name
            out.append("Thread \(number)\(crashed ? " crashed" : "")\(label.map { " (\($0))" } ?? ""):")
            for (index, frame) in thread.frames.enumerated() {
                let image = images.indices.contains(frame.imageIndex) ? images[frame.imageIndex] : nil
                let imageName = image?.name ?? "???"
                let found = resolved[frame.imageIndex]?[frame.imageOffset]
                var function = found?.function ?? frame.symbol.map { name in
                    frame.symbolLocation.map { "\(name) + \($0)" } ?? name
                }
                if function == nil { function = String(format: "0x%llx", frame.imageOffset) }
                var location = found?.location
                if location == nil, let file = frame.sourceFile {
                    location = frame.sourceLine.map { "\(file):\($0)" } ?? file
                }
                let number = String(index).padding(toLength: 3, withPad: " ", startingAt: 0)
                let name = imageName.padding(toLength: max(imageName.count, 24), withPad: " ", startingAt: 0)
                out.append("  \(number) \(name) \(function!)\(location.map { "  (\($0))" } ?? "")")
            }
        }
        return out.joined(separator: "\n")
    }
}

/// Resolves frames with llvm-symbolizer (from the Swift toolchain) against local copies of the
/// binaries: the device's libraries from `xtool symbols`, and the app from the build output.
struct CrashSymbolicator {
    var systemRoot: URL?
    var appBinaries: [URL]

    /// Offsets to resolve, per image index.
    func resolve(_ report: CrashReport, allThreads: Bool) async -> [Int: [UInt64: (function: String?, location: String?)]] {
        guard let body = report.body, let images = body.usedImages else { return [:] }
        var wanted: [Int: Set<UInt64>] = [:]
        var returnAddresses: Set<String> = []
        for (number, thread) in (body.threads ?? []).enumerated() {
            guard allThreads || thread.triggered == true || number == body.faultingThread else { continue }
            for (index, frame) in thread.frames.enumerated() where images.indices.contains(frame.imageIndex) {
                let isApp = Self.isAppImage(images[frame.imageIndex])
                // System frames the device already named don't need a lookup.
                guard isApp || frame.symbol == nil else { continue }
                wanted[frame.imageIndex, default: []].insert(frame.imageOffset)
                if index > 0 { returnAddresses.insert("\(frame.imageIndex):\(frame.imageOffset)") }
            }
        }
        var result: [Int: [UInt64: (function: String?, location: String?)]] = [:]
        for (imageIndex, offsets) in wanted {
            let image = images[imageIndex]
            guard let file = localFile(for: image),
                  let macho = MachOInfo(file: file),
                  image.uuid.map({ $0.lowercased() == macho.uuid?.lowercased() }) ?? true else { continue }
            let ordered = offsets.sorted()
            // A return address points after the call; look up the call itself for the line.
            let addresses = ordered.map { offset in
                macho.textVMAddress + offset - (returnAddresses.contains("\(imageIndex):\(offset)") && offset > 0 ? 1 : 0)
            }
            guard let symbols = await Self.symbolize(file: file, addresses: addresses) else { continue }
            for (offset, symbol) in zip(ordered, symbols) {
                result[imageIndex, default: [:]][offset] = symbol
            }
        }
        return result
    }

    static func isAppImage(_ image: CrashReport.Body.Image) -> Bool {
        guard let path = image.path else { return false }
        return path.contains(".app/") && !path.hasPrefix("/System/") && !path.hasPrefix("/usr/")
    }

    private func localFile(for image: CrashReport.Body.Image) -> URL? {
        guard let path = image.path else { return nil }
        if Self.isAppImage(image) {
            let name = (path as NSString).lastPathComponent
            return appBinaries.first { $0.lastPathComponent == name }
        }
        guard let systemRoot else { return nil }
        let file = systemRoot.appending(path: String(path.drop(while: { $0 == "/" })))
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    private static func symbolize(file: URL, addresses: [UInt64]) async -> [(function: String?, location: String?)]? {
        guard let result = try? await Subprocess.run(
            .name("llvm-symbolizer"),
            arguments: Arguments(["--obj=\(file.path)", "--default-arch=arm64", "--no-inlines", "--demangle"]
                + addresses.map { String(format: "0x%llx", $0) }),
            output: .string(limit: 16 * 1024 * 1024),
            error: .discarded
        ), result.terminationStatus.isSuccess else { return nil }
        let output = result.standardOutput
        let blocks = output.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { $0.split(separator: "\n", omittingEmptySubsequences: true) }
            .filter { !$0.isEmpty }
        guard blocks.count == addresses.count else { return nil }
        let functions = await demangle(blocks.map { String($0[0]) })
        return zip(blocks, functions).map { block, function in
            let name = function == "??" ? nil : function
            let location = block.count > 1 ? Self.formatSymbolizerLocation(block[1]) : nil
            return (name, location)
        }
    }

    /// Formats an llvm-symbolizer location line (`path/File.swift:12:5`, `C:\dir\File.swift:12:5`,
    /// or `C:\dir\File.swift:12`) as `File.swift:12`, ignoring drive-letter colons and `:0` lines.
    static func formatSymbolizerLocation(_ raw: Substring) -> String? {
        guard !raw.hasPrefix("??"),
              let (rest1, num1) = splitTrailingNumber(raw) else { return nil }
        let filePart: Substring
        let line: UInt64
        if let (rest2, num2) = splitTrailingNumber(rest1) {
            // <file>:<line>:<column>
            filePart = rest2
            line = num2
        } else {
            // <file>:<line>
            filePart = rest1
            line = num1
        }
        guard line > 0 else { return nil }
        var basename = filePart.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last ?? filePart
        // Strip a bare drive prefix such as `C:File.swift`.
        if basename.count > 2, basename.first?.isLetter == true,
           basename[basename.index(after: basename.startIndex)] == ":" {
            basename = basename.dropFirst(2)
        }
        guard !basename.isEmpty, basename != "??" else { return nil }
        return "\(basename):\(line)"
    }

    private static func splitTrailingNumber(_ text: Substring) -> (Substring, UInt64)? {
        guard let colon = text.lastIndex(of: ":") else { return nil }
        let suffix = text[text.index(after: colon)...]
        guard !suffix.isEmpty, suffix.allSatisfy(\.isASCII), let value = UInt64(suffix) else { return nil }
        return (text[..<colon], value)
    }

    /// Swift names through swift-demangle; unchanged if it isn't around.
    private static func demangle(_ names: [String]) async -> [String] {
        guard names.contains(where: { $0.hasPrefix("$s") || $0.hasPrefix("_$s") }),
              let result = try? await Subprocess.run(
                .name("swift-demangle"),
                arguments: ["--simplified"],
                input: .string(names.joined(separator: "\n") + "\n"),
                output: .string(limit: 16 * 1024 * 1024),
                error: .discarded
              ) else { return names }
        let output = result.standardOutput
        let lines = output.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        return lines.count >= names.count ? lines.prefix(names.count).map(String.init) : names
    }
}

/// The bits of a Mach-O (thin, or the arm64 slice of a fat file) needed to turn offsets into
/// addresses: the __TEXT segment's address and the UUID.
struct MachOInfo {
    var textVMAddress: UInt64
    var uuid: String?

    init?(file: URL) {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4096) else { return nil }
        self.init(data: head, readAt: { offset, count in
            try? handle.seek(toOffset: offset)
            return (try? handle.read(upToCount: count)) ?? Data()
        })
    }

    init?(data head: Data, readAt: (UInt64, Int) -> Data) {
        var header = head
        var sliceOffset: UInt64 = 0
        if Self.u32be(head, 0) == 0xCAFE_BABE {
            let count = Int(Self.u32be(head, 4) ?? 0)
            var slice: UInt64?
            for i in 0..<count {
                let entry = 8 + i * 20
                if Self.u32be(head, entry) == 0x0100_000C, let offset = Self.u32be(head, entry + 8) {
                    slice = UInt64(offset)
                    break
                }
            }
            guard let slice else { return nil }
            sliceOffset = slice
            header = readAt(slice, 64 * 1024)
        }
        guard Self.u32le(header, 0) == 0xFEED_FACF,
              let ncmds = Self.u32le(header, 16), let sizeofcmds = Self.u32le(header, 20) else { return nil }
        if header.count < 32 + Int(sizeofcmds) {
            header = readAt(sliceOffset, 32 + Int(sizeofcmds))
            if header.count < 32 + Int(sizeofcmds) { return nil }
        }
        var text: UInt64?
        var uuid: String?
        var offset = 32
        for _ in 0..<ncmds {
            guard let cmd = Self.u32le(header, offset), let size = Self.u32le(header, offset + 4),
                  size >= 8, offset + Int(size) <= header.count else { break }
            if cmd == 0x19, size >= 32 {
                let name = header.subdata(in: header.startIndex + offset + 8..<header.startIndex + offset + 24)
                if String(decoding: name.prefix { $0 != 0 }, as: UTF8.self) == "__TEXT" {
                    text = Self.u64le(header, offset + 24)
                }
            } else if cmd == 0x1B, size >= 24 {
                let bytes = [UInt8](header.subdata(in: header.startIndex + offset + 8..<header.startIndex + offset + 24))
                let hex = bytes.map { String(format: "%02X", $0) }.joined()
                let parts = [hex.prefix(8), hex.dropFirst(8).prefix(4), hex.dropFirst(12).prefix(4),
                             hex.dropFirst(16).prefix(4), hex.dropFirst(20)]
                uuid = parts.joined(separator: "-")
            }
            offset += Int(size)
        }
        guard let text else { return nil }
        textVMAddress = text
        self.uuid = uuid
    }

    private static func u32le(_ data: Data, _ offset: Int) -> UInt32? {
        guard offset + 4 <= data.count else { return nil }
        return data.subdata(in: data.startIndex + offset..<data.startIndex + offset + 4)
            .enumerated().reduce(0) { $0 | UInt32($1.element) << (8 * $1.offset) }
    }

    private static func u64le(_ data: Data, _ offset: Int) -> UInt64? {
        guard let low = u32le(data, offset), let high = u32le(data, offset + 4) else { return nil }
        return UInt64(high) << 32 | UInt64(low)
    }

    private static func u32be(_ data: Data, _ offset: Int) -> UInt32? {
        u32le(data, offset)?.byteSwapped
    }
}
