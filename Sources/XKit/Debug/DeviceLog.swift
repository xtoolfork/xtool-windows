import Foundation
import SwiftyMobileDevice
internal import libimobiledevice

/// The device's live system log (`com.apple.syslog_relay`, what idevicesyslog reads).
public enum DeviceLog {
    public struct Unavailable: Error, CustomStringConvertible {
        public var description: String
    }

    /// One log line: `Dec 11 12:34:56 iPhone Process(Library)[pid] <Level>: message`.
    public struct Line: Sendable, Equatable {
        public var text: String
        /// The process name (`Process` above), if the line has the usual shape.
        public var process: String?
        public var pid: Int?
        /// `Notice`, `Error`, `Debug`, ...
        public var level: String?

        public init(_ text: String) {
            self.text = text
            // After "Mon DD HH:MM:SS device ", the process field runs to the first space.
            let fields = text.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
            guard fields.count >= 6 else { return }
            let source = fields[4]
            if let bracket = source.firstIndex(of: "[") {
                let name = source[..<bracket]
                process = String(name.split(separator: "(", maxSplits: 1).first ?? name)
                let pidText = source[source.index(after: bracket)...].prefix { $0.isNumber }
                pid = Int(pidText)
            }
            let rest = fields[5]
            if rest.hasPrefix("<"), let end = rest.firstIndex(of: ">") {
                level = String(rest[rest.index(after: rest.startIndex)..<end])
            }
        }
    }

    /// Streams log lines until `shouldStop` returns true or `handle` returns false. Blocks the calling thread.
    public static func stream(
        device: Device,
        shouldStop: () -> Bool = { false },
        handle: (Line) -> Bool
    ) throws {
        var client: syslog_relay_client_t?
        let status = syslog_relay_client_start_service(device.raw, &client, "xtool-logs")
        guard status == SYSLOG_RELAY_E_SUCCESS, let client else {
            throw Unavailable(description: "couldn't start the device's log service (error \(status.rawValue))")
        }
        defer { syslog_relay_client_free(client) }

        var pending: [UInt8] = []
        var buffer = [CChar](repeating: 0, count: 16 * 1024)
        while !shouldStop() {
            var received: UInt32 = 0
            let result = buffer.withUnsafeMutableBufferPointer {
                syslog_relay_receive_with_timeout(client, $0.baseAddress, UInt32($0.count), &received, 500)
            }
            if shouldStop() { return }
            if result != SYSLOG_RELAY_E_SUCCESS && result != SYSLOG_RELAY_E_TIMEOUT {
                throw Unavailable(description: "the device's log stream ended (error \(result.rawValue))")
            }
            for byte in buffer.prefix(Int(received)) {
                let byte = UInt8(bitPattern: byte)
                switch byte {
                case 0:
                    continue
                case UInt8(ascii: "\n"):
                    let line = Line(decodeVis(pending))
                    pending.removeAll(keepingCapacity: true)
                    if shouldStop() || !handle(line) { return }
                default:
                    pending.append(byte)
                }
            }
        }
    }

    /// The relay escapes non-ASCII bytes with vis(3): `\M-x` is x|0x80, `\M^x` a meta-control
    /// byte, `\^x` a control byte, `\\` a backslash. UTF-8 text (Russian, emoji) comes back.
    public static func decodeVis(_ bytes: [UInt8]) -> String {
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        func at(_ index: Int) -> UInt8? { index < bytes.count ? bytes[index] : nil }
        func control(_ c: UInt8) -> UInt8 { c == UInt8(ascii: "?") ? 0x7F : c & 0x1F }
        while i < bytes.count {
            let c = bytes[i]
            guard c == UInt8(ascii: "\\"), let next = at(i + 1) else {
                out.append(c)
                i += 1
                continue
            }
            switch next {
            case UInt8(ascii: "M"):
                if at(i + 2) == UInt8(ascii: "-"), let x = at(i + 3) {
                    out.append(x | 0x80)
                    i += 4
                } else if at(i + 2) == UInt8(ascii: "^"), let x = at(i + 3) {
                    out.append(control(x) | 0x80)
                    i += 4
                } else {
                    out.append(c)
                    i += 1
                }
            case UInt8(ascii: "^"):
                if let x = at(i + 2) {
                    out.append(control(x))
                    i += 3
                } else {
                    out.append(c)
                    i += 1
                }
            case UInt8(ascii: "\\"):
                out.append(c)
                i += 2
            default:
                out.append(c)
                i += 1
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
}
