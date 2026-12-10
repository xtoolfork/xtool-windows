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
