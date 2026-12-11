import Foundation
import ArgumentParser
import Dependencies
import Subprocess
import XCLIUtils
import XKit
import XUtils

/// Sets up a device's system symbols (see `DeviceSymbols`): downloads its dyld shared cache over
/// the CoreDevice tunnel, as Xcode does when it prepares a device, and splits it into the
/// libraries lldb reads.
struct SymbolsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "symbols",
        abstract: "Download a device's system symbols for faster debugging (iOS 17+)",
        discussion: """
        `xtool dev run --debug` and `xtool launch --debug` hand them to lldb, which then reads \
        system libraries from disk instead of the device. Splitting the shared cache into \
        libraries uses blacktop/ipsw (`ipsw` on PATH, or XTOOL_IPSW); without it the cache is \
        downloaded and the command to finish is printed.
        """
    )

    @OptionGroup var connectionOptions: ConnectionOptions

    @Flag(help: "Download again even if this iOS build's symbols are set up")
    var force = false

    func run() async throws {
        guard CoreDeviceSession.isAvailable else { throw Console.Error("\(CoreDeviceSession.Unavailable())") }
        let client = try await connectionOptions.client()
        guard let symbols = DeviceSymbols.lookup(for: client.device) else {
            throw Console.Error("Could not read the device's iOS build")
        }
        if symbols.isInstalled && !force {
            d.out.print("Already set up: \(symbols.directory.path)")
            return
        }

        let session = switch client.connectionType {
        case .usb:
            try CoreDeviceSession(udid: client.udid)
        case .network:
            try CoreDeviceSession(networkUDID: client.udid, pairingFile: PairCommand.pairingFile(udid: client.udid))
        }
        let cache = symbols.directory.deletingLastPathComponent().appending(path: "SharedCache", directoryHint: .isDirectory)
        d.out.print("Downloading the shared cache from \(client.deviceName) (several GB)...", flush: true)
        let reporter = PercentReporter()
        let files = try session.fetchSymbols(into: cache) { done, total in
            reporter.report(done: done, total: total)
        }
        d.out.print("")
        guard let main = Self.mainCache(in: files, root: cache) else {
            throw Console.Error("The device sent no dyld shared cache (\(files.count) files)")
        }

        guard let ipsw = Self.ipsw() else {
            d.out.print("""
            Downloaded to \(cache.path). To finish, split it with blacktop/ipsw:
              ipsw dyld extract --all -o "\(symbols.directory.path)" "\(main.path)"
            """)
            return
        }
        d.out.print("Extracting libraries...", flush: true)
        let result = try await Subprocess.run(
            ipsw,
            arguments: ["dyld", "extract", "--all", "-o", symbols.directory.path, main.path],
            output: .discarded,
            error: .string(limit: 64 * 1024)
        )
        guard result.terminationStatus.isSuccess else {
            throw Console.Error("ipsw failed:\n\(result.standardError ?? "")")
        }
        d.out.print("Done: \(symbols.directory.path)")
    }

    /// The main cache file (`dyld_shared_cache_arm64e`, not a `.01`/`.symbols` subcache).
    static func mainCache(in devicePaths: [String], root: URL) -> URL? {
        devicePaths
            .filter { ($0 as NSString).lastPathComponent.hasPrefix("dyld_shared_cache_arm64") }
            .filter { !($0 as NSString).lastPathComponent.contains(".") }
            .sorted { $0.hasSuffix("arm64e") && !$1.hasSuffix("arm64e") }
            .first
            .map { root.appending(path: String($0.drop(while: { $0 == "/" }))) }
    }

    private static func ipsw() -> Executable? {
        if let path = ProcessInfo.processInfo.environment["XTOOL_IPSW"] {
            return .path(FilePath(path))
        }
        let paths = (ProcessInfo.processInfo.environment["PATH"] ?? ProcessInfo.processInfo.environment["Path"] ?? "")
        #if os(Windows)
        let separator: Character = ";"
        let name = "ipsw.exe"
        #else
        let separator: Character = ":"
        let name = "ipsw"
        #endif
        for directory in paths.split(separator: separator) {
            let candidate = URL(fileURLWithPath: String(directory)).appending(path: name)
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return .path(FilePath(candidate.path))
            }
        }
        return nil
    }
}

/// Prints whole percents as they change.
private final class PercentReporter: @unchecked Sendable {
    private let lock = NSLock()
    private var last = -1

    func report(done: UInt64, total: UInt64) {
        guard total > 0 else { return }
        let percent = Int(done * 100 / total)
        lock.lock()
        defer { lock.unlock() }
        guard percent != last else { return }
        last = percent
        print("\r\(percent)%", terminator: "")
        fflush(stdout)
    }
}
