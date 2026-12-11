import Foundation
import SwiftyMobileDevice
internal import libimobiledevice

/// The device's crash logs (`com.apple.crashreportcopymobile`, an AFC view of
/// /var/mobile/Library/Logs/CrashReporter).
public final class DeviceCrashReports {
    public struct Report: Sendable {
        /// Path relative to the crash report directory.
        public var path: String
        public var size: Int
        public var modified: Date
    }

    public struct Failure: Error, CustomStringConvertible {
        public var description: String
    }

    private let afc: AFCClient

    /// Moves new reports into place (`com.apple.crashreportmover`), then opens the copy service.
    public init(device: Device) throws {
        let lockdown = try LockdownClient(device: device, label: "xtool-crashes", performHandshake: true)
        Self.moveNewReports(device: device, lockdown: lockdown)
        let service = try lockdown.startService(identifier: "com.apple.crashreportcopymobile")
        afc = try AFCClient(device: device, service: service)
    }

    /// The mover answers "ping" once it has moved fresh reports where the copy service sees them.
    /// Best effort: without it older reports are still there.
    private static func moveNewReports(device: Device, lockdown: LockdownClient) {
        guard let service = try? lockdown.startService(identifier: "com.apple.crashreportmover") else { return }
        var client: service_client_t?
        guard service_client_new(device.raw, service.raw, &client) == SERVICE_E_SUCCESS, let client else { return }
        defer { service_client_free(client) }
        var ping = [CChar](repeating: 0, count: 4)
        var received: UInt32 = 0
        _ = ping.withUnsafeMutableBufferPointer {
            service_receive_with_timeout(client, $0.baseAddress, 4, &received, 10_000)
        }
    }

    /// Every report, newest first.
    public func list() throws -> [Report] {
        var reports: [Report] = []
        try walk("", into: &reports)
        return reports.sorted { $0.modified > $1.modified }
    }

    private func walk(_ directory: String, into reports: inout [Report]) throws {
        for name in try afc.contentsOfDirectory(at: Self.url(directory)) where name != "." && name != ".." {
            let path = directory.isEmpty ? name : "\(directory)/\(name)"
            guard let info = try? afc.fileInfo(for: Self.url(path)) else { continue }
            if info["st_ifmt"] == "S_IFDIR" {
                try walk(path, into: &reports)
            } else if info["st_ifmt"] == "S_IFREG" {
                // st_mtime is in nanoseconds.
                let nanoseconds = Double(info["st_mtime"] ?? "0") ?? 0
                reports.append(Report(
                    path: path,
                    size: Int(info["st_size"] ?? "0") ?? 0,
                    modified: Date(timeIntervalSince1970: nanoseconds / 1_000_000_000)
                ))
            }
        }
    }

    public func read(_ report: Report) throws -> Data {
        let file = try afc.open(Self.url(report.path), mode: .readOnly)
        var data = Data()
        while true {
            let chunk = try file.read(maxLength: 64 * 1024)
            if chunk.isEmpty { break }
            data.append(chunk)
        }
        return data
    }

    public func remove(_ report: Report) throws {
        try afc.removeItem(at: Self.url(report.path))
    }

    private static func url(_ path: String) -> URL {
        URL(fileURLWithPath: "/" + path)
    }
}
