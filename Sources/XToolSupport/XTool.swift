import XCLIUtils
import Foundation
import ConcurrencyExtras
#if os(Windows)
import WinSDK
#endif
import XKit
import ArgumentParser
import XUtils
import Dependencies
@_spi(SourceKitLSP) import SKLogging

public enum XTool {
    public static func run(arguments: [String]? = nil) async throws {
        configureLogging()
        TemporaryDirectory.prepare()
        await XToolCommand.cancellableMain(arguments)
    }
}

private struct XToolCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "xtool",
        abstract: "Cross-platform Xcode replacement",
        version: "xtool \(XTool.version)",
        subcommands: [
            EmulateToolCommand.self,
            FlutterBackendCommand.self,
        ],
        groupedSubcommands: [
            CommandGroup(
                name: "Configuration",
                subcommands: [
                    SetupCommand.self,
                    DoctorCommand.self,
                    AuthCommand.self,
                    SDKCommand.self,
                    MetalToolchainCommand.self,
                ]
            ),
            CommandGroup(
                name: "Development",
                subcommands: [
                    NewCommand.self,
                    DevCommand.self,
                    DSCommand.self,
                ]
            ),
            CommandGroup(
                name: "Device",
                subcommands: [
                    DevicesCommand.self,
                    AppsCommand.self,
                    LogsCommand.self,
                    CrashesCommand.self,
                    InstallCommand.self,
                    UninstallCommand.self,
                    LaunchCommand.self,
                    PairCommand.self,
                    SymbolsCommand.self,
                    ControlCommand.self,
                ]
            )
        ]
    )
}

#if compiler(<6.2)
private typealias SendableMetatype = Any
#endif

extension ParsableCommand where Self: SendableMetatype {
    fileprivate static func cancellableMain(_ arguments: [String]? = nil) async {
        #if os(Windows)
        enableGitLongPaths()
        #endif
        let (canStart, cont) = AsyncStream.makeStream(of: Never.self)
        let task = Task {
            for await _ in canStart {}
            guard !Task.isCancelled else { return }
            do {
                @Dependency(\.shutdownRegistry) var shutdownRegistry
                defer { await shutdownRegistry.shutdown() }
                var command = try self.parseAsRoot(arguments)
                if var asyncCommand = command as? AsyncParsableCommand {
                    try await asyncCommand.run()
                } else {
                    try command.run()
                }
            } catch where error is CancellationError || Task.isCancelled {
                d.out.print("Cancelled.", stream: .stderr)
                self.exit()
            } catch {
                if ProcessInfo.processInfo.environment["XTL_DEBUG_ERRORS"] != nil {
                    d.out.print("ERROR DETAILS:")
                    d.out.print(String(reflecting: error))
                }
                self.exit(withError: error)
            }
        }

        #if os(Windows)
        // No signal sources on Windows: Ctrl+C (and Ctrl+Break) arrive on a console control handler.
        // The first one cancels; another one gets the default handling, which ends the process.
        ConsoleInterrupt.install { task.cancel() }
        #else
        signal(SIGINT, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGINT)
        source.setEventHandler { task.cancel() }
        source.resume()
        #endif

        cont.finish()

        await task.value
    }
}

#if os(Windows)
private enum ConsoleInterrupt {
    private static let onInterrupt = LockIsolated<(@Sendable () -> Void)?>(nil)

    static func install(_ handler: @escaping @Sendable () -> Void) {
        onInterrupt.setValue(handler)
        SetConsoleCtrlHandler({ event in
            guard event == DWORD(CTRL_C_EVENT) || event == DWORD(CTRL_BREAK_EVENT) else { return false }
            // take the handler: a second press isn't handled here
            let handler = ConsoleInterrupt.onInterrupt.withValue { value in
                defer { value = nil }
                return value
            }
            guard let handler else { return false }
            handler()
            return true
        }, true)
    }
}
#endif

extension XTool {
    fileprivate static func configureLogging() {
        // SKLogging (for swift-tools-protocols)
        LoggingScope.configureDefaultLoggingSubsystem("sh.xtool")
        LogConfig.logLevel = .default
        // xtool
        Signposter.setup()
    }
}

#if os(Windows)
/// Package checkouts sit deep in a project (`xtool/.xtool-tmp/packages/<hash>/xtool-deps/.build/...`),
/// past Windows' 260-character limit once git adds its own paths; git then fails with
/// "'$GIT_DIR' too big". Turn on `core.longpaths` for the git processes xtool starts, through
/// git's environment configuration, leaving the user's git config alone.
private func enableGitLongPaths() {
    let environment = ProcessInfo.processInfo.environment
    let count = environment["GIT_CONFIG_COUNT"].flatMap(Int.init) ?? 0
    for index in 0..<count where environment["GIT_CONFIG_KEY_\(index)"]?.lowercased() == "core.longpaths" {
        return
    }
    _putenv_s("GIT_CONFIG_KEY_\(count)", "core.longpaths")
    _putenv_s("GIT_CONFIG_VALUE_\(count)", "true")
    _putenv_s("GIT_CONFIG_COUNT", "\(count + 1)")
}
#endif
