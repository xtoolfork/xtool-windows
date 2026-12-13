import Foundation
import ArgumentParser
import ConcurrencyExtras
import Dependencies
import SwiftyMobileDevice
import XKit
import XUtils

/// The device's live log, like Console on a Mac.
struct LogsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "logs",
        abstract: "Stream a device's live log",
        discussion: """
        Without filters this is everything the device logs, which is a lot. --app narrows it to one \
        installed app's process; --process to any process by name; --grep to lines containing text.
        """
    )

    @OptionGroup var connectionOptions: ConnectionOptions

    @Option(help: "Only this installed app (bundle ID)")
    var app: String?

    @Option(help: "Only processes with this name (repeatable)")
    var process: [String] = []

    @Option(help: "Only lines containing this text, ignoring case (repeatable; any matches)")
    var grep: [String] = []

    @Flag(help: "Only errors and faults")
    var errors = false

    func run() async throws {
        let client = try await connectionOptions.client()
        var processes = Set(process)
        if let app {
            processes.insert(try Self.executable(of: app, on: client.device))
        }
        let needles = grep.map { $0.lowercased() }
        let errorsOnly = errors

        let device = client.device
        let allowedProcesses = processes
        d.out.print("Streaming the log of \(client.deviceName) (Ctrl+C to stop)...", flush: true)
        let stopped = LockIsolated(false)
        try await withTaskCancellationHandler {
            try await Task { @concurrent in
                try DeviceLog.stream(
                    device: device,
                    shouldStop: { Task.isCancelled || stopped.value }
                ) { line in
                    guard !Task.isCancelled && !stopped.value else { return false }
                    if !allowedProcesses.isEmpty, !allowedProcesses.contains(line.process ?? "") { return true }
                    if errorsOnly, !["Error", "Fault", "Critical"].contains(line.level ?? "") { return true }
                    if !needles.isEmpty {
                        let text = line.text.lowercased()
                        guard needles.contains(where: text.contains) else { return true }
                    }
                    d.out.print(line.text, flush: true)
                    return true
                }
            }.value
        } onCancel: {
            stopped.setValue(true)
        }
        if Task.isCancelled {
            throw CancellationError()
        }
    }

    /// An app's process name: its CFBundleExecutable.
    static func executable(of bundleID: String, on device: Device) throws -> String {
        struct Info: Decodable { var CFBundleExecutable: String? }
        let proxy = try InstallationProxyClient(device: device, label: "xtool-logs")
        let found = try proxy.lookup(
            resultType: Info.self,
            apps: [bundleID],
            options: .init(returnAttributes: ["CFBundleExecutable"])
        )
        guard let name = found[bundleID]?.CFBundleExecutable else {
            throw ValidationError("\(bundleID) isn't installed on the device")
        }
        return name
    }
}
