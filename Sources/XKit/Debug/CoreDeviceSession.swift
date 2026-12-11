import Foundation

#if XTL_IDEVICE
internal import Idevice
#endif

/// iOS 17+ device services (process control, debugserver, DDI mounting) live
/// behind the CoreDevice tunnel, which the lockdown path in `Debugger` can't
/// reach. They come from swift-idevice, an opt-in dependency (`XTL_IDEVICE=1`,
/// see Package.swift); without it `isAvailable` is false and `init` throws.
public final class CoreDeviceSession: Sendable {
    public struct Unavailable: Error, CustomStringConvertible {
        public init() {}

        public var description: String {
            "iOS 17+ device services need an xtool built with XTL_IDEVICE=1 (swift-idevice)"
        }
    }

    public static var isAvailable: Bool {
        #if XTL_IDEVICE
        true
        #else
        false
        #endif
    }

    #if XTL_IDEVICE
    private let session: Session
    #endif

    /// Opens the tunnel over USB. Fails on devices before iOS 17, which have
    /// no CoreDeviceProxy.
    public init(udid: String) throws {
        #if XTL_IDEVICE
        session = try Session(udid: udid)
        #else
        throw Unavailable()
        #endif
    }

    /// Opens the tunnel over Wi-Fi: to the device's address that usbmuxd reports (Wi-Fi sync),
    /// with the remote pairing in `pairingFile` (from `pairForNetwork`). A device that doesn't
    /// trust the pairing would show a PIN; nobody can type it here, so that fails instead.
    public init(networkUDID udid: String, pairingFile: URL) throws {
        #if XTL_IDEVICE
        guard FileManager.default.fileExists(atPath: pairingFile.path) else {
            throw NetworkUnavailable.notPaired
        }
        // usbmuxd lists the device with Wi-Fi sync; a device paired over the network
        // (`pairOverNetwork`) may not be listed, so fall back to the address it was paired at.
        let listed = try Idevice.Device.list()
            .first(where: { $0.udid == udid && $0.connection == .network })?.address
        guard let address = listed ?? Self.savedAddress(for: pairingFile) else {
            throw NetworkUnavailable.notOnNetwork
        }
        session = try Session(address: address, hostname: Self.hostname, pairingFile: pairingFile)
        #else
        throw Unavailable()
        #endif
    }

    /// Opens the tunnel over Wi-Fi straight to lockdown at `address` (TCP 62078) with the
    /// computer's lockdown pairing record, without usbmuxd listing the device.
    public init(lockdownAddress address: String, pairingRecord: URL) throws {
        #if XTL_IDEVICE
        session = try Session(lockdownAddress: address, pairingRecord: pairingRecord)
        #else
        throw Unavailable()
        #endif
    }

    /// Where usbmuxd keeps the computer's lockdown pairing records.
    public static var lockdownRecordsDirectory: URL {
        #if os(Windows)
        let base = ProcessInfo.processInfo.environment["ProgramData"] ?? "C:/ProgramData"
        return URL(fileURLWithPath: base).appending(path: "Apple/Lockdown", directoryHint: .isDirectory)
        #elseif os(macOS)
        return URL(fileURLWithPath: "/var/db/lockdown", isDirectory: true)
        #else
        return URL(fileURLWithPath: "/var/lib/lockdown", isDirectory: true)
        #endif
    }

    /// The lockdown pairing record for `udid`, or the only device record there is.
    public static func lockdownRecord(udid: String?) throws -> URL {
        let directory = lockdownRecordsDirectory
        if let udid { return directory.appending(path: "\(udid).plist") }
        let records = ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasSuffix(".plist") && $0 != "SystemConfiguration.plist" }
        guard records.count == 1 else {
            throw NetworkUnavailable.ambiguousRecord(records.count)
        }
        return directory.appending(path: records[0])
    }

    public enum NetworkUnavailable: Error, CustomStringConvertible {
        case notPaired
        case notOnNetwork
        case noIdentity
        case ambiguousRecord(Int)

        public var description: String {
            switch self {
            case .notPaired:
                "no Wi-Fi pairing with this device; connect it over USB once and run `xtool devices pair`"
            case .notOnNetwork:
                "the device isn't on the network (Wi-Fi sync on, same network as this computer?)"
            case .noIdentity:
                "the device didn't report its UDID"
            case .ambiguousRecord(let count):
                count == 0
                    ? "no lockdown pairing record on this computer; connect the device by USB and trust it once"
                    : "\(count) paired devices; pick one with --udid"
            }
        }
    }

    /// Pairs this computer with the device over USB for `init(networkUDID:pairingFile:)`. The
    /// device shows a PIN, which `pin` returns (nil cancels).
    public static func pairForNetwork(
        udid: String,
        pairingFile: URL,
        pin: @escaping @Sendable () -> String?
    ) throws {
        #if XTL_IDEVICE
        try FileManager.default.createDirectory(
            at: pairingFile.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try RemotePairing.pairOverUSB(udid: udid, hostname: hostname, file: pairingFile, pin: pin)
        #else
        throw Unavailable()
        #endif
    }

    /// Pairs this computer with the device at `address` over Wi-Fi, with no cable: the device shows
    /// a PIN, which `pin` returns. Writes the pairing to `pairingFile(udid)` and the address next to
    /// it, and returns the device's UDID.
    public static func pairOverNetwork(
        address: String,
        pairingFile: (_ udid: String) -> URL,
        pin: @escaping @Sendable () -> String?
    ) throws -> String {
        #if XTL_IDEVICE
        let staging = FileManager.default.temporaryDirectory
            .appending(path: "xtool-pairing-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: staging) }
        let session = try Session(address: address, hostname: hostname, pairingFile: staging, pin: pin)
        guard case .string(let udid)? = try session.info().properties["UniqueDeviceID"] else {
            throw NetworkUnavailable.noIdentity
        }
        let file = pairingFile(udid)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: staging, to: file)
        try Data(address.utf8).write(to: addressFile(for: file))
        return udid
        #else
        throw Unavailable()
        #endif
    }

    private static func addressFile(for pairingFile: URL) -> URL {
        pairingFile.deletingPathExtension().appendingPathExtension("address")
    }

    private static func savedAddress(for pairingFile: URL) -> String? {
        (try? Data(contentsOf: addressFile(for: pairingFile)))
            .flatMap { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The name the device lists this computer under.
    private static var hostname: String {
        ProcessInfo.processInfo.hostName
    }

    /// Mounts the personalized developer disk image from `directory` unless one
    /// is mounted. Returns whether this call mounted it.
    @discardableResult
    public func mountDeveloperDiskImage(from directory: URL) throws -> Bool {
        #if XTL_IDEVICE
        try session.mountDeveloperDiskImage(from: directory)
        #else
        throw Unavailable()
        #endif
    }

    /// Launches an installed app and returns its pid.
    public func launch(bundleID: String, arguments: [String], suspended: Bool) throws -> UInt64 {
        #if XTL_IDEVICE
        try session.launch(bundleID: bundleID, arguments: arguments, suspended: suspended)
        #else
        throw Unavailable()
        #endif
    }

    /// Downloads the device's dyld shared cache into `directory` (each file at its device path,
    /// `System/Library/Caches/com.apple.dyld/...`). Returns the device paths written.
    public func fetchSymbols(
        into directory: URL,
        progress: (@Sendable (_ done: UInt64, _ total: UInt64) -> Void)? = nil
    ) throws -> [String] {
        #if XTL_IDEVICE
        try session.fetchSymbols(into: directory, progress: progress).map(\.path)
        #else
        throw Unavailable()
        #endif
    }

    /// The screen as PNG, or JPEG with `jpeg` (CoreDevice screen capture, from the DDI).
    public func screenshot(jpeg: Bool) throws -> Data {
        #if XTL_IDEVICE
        try session.screenshot(jpeg: jpeg)
        #else
        throw Unavailable()
        #endif
    }

    /// Taps at fractions (0...1) of the screen's width and height.
    public func tap(x: Double, y: Double) throws {
        #if XTL_IDEVICE
        try session.tap(x: x, y: y)
        #else
        throw Unavailable()
        #endif
    }

    /// Swipes between two points given as fractions of the screen.
    public func swipe(from start: (x: Double, y: Double), to end: (x: Double, y: Double), steps: UInt32) throws {
        #if XTL_IDEVICE
        try session.swipe(from: start, to: end, steps: steps)
        #else
        throw Unavailable()
        #endif
    }

    /// Types ASCII text into the focused field.
    public func type(_ text: String) throws {
        #if XTL_IDEVICE
        try session.type(text)
        #else
        throw Unavailable()
        #endif
    }

    /// Presses a hardware button by HID usage page and usage.
    public func pressButton(usagePage: UInt32, usage: UInt32, holdMilliseconds: UInt64) throws {
        #if XTL_IDEVICE
        try session.pressButton(usagePage: usagePage, usage: usage, holdMilliseconds: holdMilliseconds)
        #else
        throw Unavailable()
        #endif
    }

    /// The device's iOS version and build from the tunnel handshake.
    public func osVersion() throws -> (version: String, build: String)? {
        #if XTL_IDEVICE
        let properties = try session.info().properties
        guard case .string(let version)? = properties["OSVersion"] ?? properties["ProductVersion"],
              case .string(let build)? = properties["BuildVersion"] else { return nil }
        return (version, build)
        #else
        throw Unavailable()
        #endif
    }

    /// Serves the device's debugserver on 127.0.0.1 for lldb until the session
    /// is released. Port 0 picks a free one; returns the port.
    public func startDebugserverBridge(port: UInt16) throws -> UInt16 {
        #if XTL_IDEVICE
        try session.startDebugserverBridge(port: port)
        #else
        throw Unavailable()
        #endif
    }
}
