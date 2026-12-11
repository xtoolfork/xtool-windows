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
        guard let address = try Idevice.Device.list()
            .first(where: { $0.udid == udid && $0.connection == .network })?.address else {
            throw NetworkUnavailable.notOnNetwork
        }
        session = try Session(address: address, hostname: Self.hostname, pairingFile: pairingFile)
        #else
        throw Unavailable()
        #endif
    }

    public enum NetworkUnavailable: Error, CustomStringConvertible {
        case notPaired
        case notOnNetwork

        public var description: String {
            switch self {
            case .notPaired:
                "no Wi-Fi pairing with this device; connect it over USB once and run `xtool devices pair`"
            case .notOnNetwork:
                "the device isn't on the network (Wi-Fi sync on, same network as this computer?)"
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
