import XCLIUtils
import XUtils
import Foundation
import XKit
import SwiftyMobileDevice
import ArgumentParser

struct LaunchCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "launch",
        abstract: "Launch an installed app"
    )

    @OptionGroup var connectionOptions: ConnectionOptions

    @Argument(
        help: "The app to launch"
    ) var bundleID: String

    @Argument(
        help: .init(
            "Launch arguments to pass to the app",
            valueName: "arg"
        )
    ) var args: [String] = []

    @Flag(
        help: "Launch suspended and serve debugserver on 127.0.0.1 for lldb (iOS 17+, xtool built with XTL_IDEVICE=1)"
    ) var debug = false

    @Option(help: "The port for --debug (default: any free port)") var debugPort: UInt16?

    func run() async throws {
        let client = try await connectionOptions.client()
        try await Self.launch(client: client, bundleID: bundleID, arguments: args, debug: debug, debugPort: debugPort)
    }

    /// Launches `bundleID` on the device; with `debug`, suspended, then serves debugserver on
    /// 127.0.0.1 until cancelled. Shared by `xtool launch` and `xtool dev run --launch/--debug`.
    static func launch(
        client: ClientDevice,
        bundleID: String,
        arguments args: [String] = [],
        debug: Bool = false,
        debugPort: UInt16? = nil
    ) async throws {
        if CoreDeviceSession.isAvailable {
            // iOS 17+ launches through the CoreDevice tunnel (over USB, or over Wi-Fi after
            // `xtool pair`); older devices have no tunnel and fall through to the lockdown
            // debugserver below.
            let session: CoreDeviceSession?
            do {
                switch client.connectionType {
                case .usb:
                    session = try CoreDeviceSession(udid: client.udid)
                case .network:
                    session = try CoreDeviceSession(
                        networkUDID: client.udid, pairingFile: PairCommand.pairingFile(udid: client.udid)
                    )
                }
            } catch {
                if debug { throw Console.Error("Could not open the CoreDevice tunnel: \(error)") }
                session = nil
            }
            if let session {
                let symbols = debug ? DeviceSymbols.lookup(for: client.device) : nil
                try await launch(
                    over: session, bundleID: bundleID, arguments: args, debug: debug, debugPort: debugPort,
                    symbols: symbols
                )
                return
            }
        }
        if debug {
            throw Console.Error("--debug needs an iOS 17+ device and \(CoreDeviceSession.Unavailable())")
        }

        let installProxy = try InstallationProxyClient(device: client.device, label: "xtool-inst")
        let executable: URL
        do {
            executable = try installProxy.executable(forBundleID: bundleID)
        } catch {
            throw Console.Error("Could not find an installed app with bundle ID '\(bundleID)'")
        }

        d.out.print("Launching \(executable.lastPathComponent)...")

        let debugserver = try DebugserverClient(device: client.device, label: "xtool")
        guard try debugserver.launch(executable: executable, arguments: args) == "OK" else {
            throw Console.Error("Launch failed (!OK)")
        }
        guard try debugserver.send(command: "qLaunchSuccess", arguments: []) == Data("OK".utf8) else {
            throw Console.Error("Launch failed (!qLaunchSuccess)")
        }
        try debugserver.send(command: "D", arguments: [])
    }

    private static func launch(
        over session: CoreDeviceSession,
        bundleID: String,
        arguments args: [String],
        debug: Bool,
        debugPort: UInt16?,
        symbols: (directory: URL, isInstalled: Bool)?
    ) async throws {
        // Process control and debugserver come from the developer disk image.
        if let sdk = try DarwinSDK.current(), sdk.iOSDeveloperDiskImageDirectory.dirExists {
            if try session.mountDeveloperDiskImage(from: sdk.iOSDeveloperDiskImageDirectory) {
                d.out.print("Mounted the developer disk image")
            }
        } else {
            d.out.print("Note: the Darwin SDK has no developer disk image (rebuild it with `xtool sdk`)")
        }

        d.out.print("Launching \(bundleID)...")
        let pid = try session.launch(bundleID: bundleID, arguments: args, suspended: debug)
        guard debug else { return }

        let port = try session.startDebugserverBridge(port: debugPort ?? 0)
        let platform = DeviceSymbols.platformCommand(sysroot: symbols.flatMap { $0.isInstalled ? $0.directory : nil })
        // Editors source this (`xtool dev vscode`), so they pick up the device's symbols too.
        let projectOutput = URL(filePath: "xtool", directoryHint: .isDirectory)
        if projectOutput.dirExists {
            try? (platform + "\n").write(to: projectOutput.appending(path: "platform.lldb"), atomically: true, encoding: .utf8)
        }
        if let symbols, !symbols.isInstalled {
            d.out.print("""
            Note: no system symbols for this iOS build, so lldb reads system libraries from the device \
            (slow). Extract the device's dyld shared cache dylibs into \(symbols.directory.path)
            """)
        }
        // memory-module-load-level: without the device's shared cache on disk lldb reads every system
        // library from device memory; `partial` skips what it can't use anyway (the in-memory symbol
        // names are <redacted>) and took the first breakpoint from ~106 s to ~9 s on iOS 27.
        // The last line is what editors wait for before attaching (`xtool dev vscode`).
        d.out.print("""
        Launched suspended, pid \(pid). In lldb (`target create <app binary>` first for symbols):
          settings set target.memory-module-load-level partial
          \(platform)
          process connect -p gdb-remote connect://127.0.0.1:\(port)
          process attach -p \(pid)
        Serving debugserver on port \(port) until interrupted (Ctrl-C).
        """, flush: true)
        // The bridge lives as long as the session.
        defer { withExtendedLifetime(session) {} }
        while true { try await Task.sleep(for: .seconds(3600)) }
    }
}
