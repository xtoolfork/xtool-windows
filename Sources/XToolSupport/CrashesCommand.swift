import Foundation
import ArgumentParser
import Dependencies
import XKit
import XUtils

/// Crash logs from the device, resolved to function names and source lines.
struct CrashesCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "crashes",
        abstract: "Get crash logs from a device, symbolicated",
        discussion: """
        Lists the device's crash logs, or with --pull saves them and prints the crashed thread with \
        function names and file:line. App frames are resolved against the build in ./xtool (or \
        --binary); system frames against `xtool symbols`. Needs llvm-symbolizer (Swift toolchain).
        """
    )

    @OptionGroup var connectionOptions: ConnectionOptions

    @Option(help: "Only reports whose name contains this (e.g. the app's name)")
    var app: String?

    @Flag(help: "Download the reports and print them symbolicated")
    var pull = false

    @Option(name: .shortAndLong, help: "Where --pull saves reports")
    var output = "crashes"

    @Option(help: "How many of the newest reports --pull takes")
    var last = 1

    @Option(help: "The app's binary with debug info, if not in ./xtool (repeatable)")
    var binary: [String] = []

    @Flag(help: "Print every thread, not just the one that crashed")
    var allThreads = false

    @Flag(help: "Delete the listed reports from the device afterwards")
    var clear = false

    func run() async throws {
        let client = try await connectionOptions.client()
        let crashes = try DeviceCrashReports(device: client.device)
        var reports = try crashes.list().filter { !$0.path.hasSuffix(".plist") }
        if let app {
            reports = reports.filter { $0.path.range(of: app, options: .caseInsensitive) != nil }
        }
        guard !reports.isEmpty else {
            d.out.print("No crash logs\(app.map { " matching \($0)" } ?? "") on the device.")
            return
        }

        if !pull {
            let format = DateFormatter()
            format.dateFormat = "yyyy-MM-dd HH:mm"
            for report in reports {
                d.out.print("\(format.string(from: report.modified))  \(report.path)  (\(report.size / 1024) KB)")
            }
            d.out.print("\n\(reports.count) report(s). `xtool crashes --pull` shows the newest symbolicated.")
        } else {
            let directory = URL(fileURLWithPath: output)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let symbolicator = CrashSymbolicator(
                systemRoot: DeviceSymbols.lookup(for: client.device).flatMap { $0.isInstalled ? $0.directory : nil },
                appBinaries: binary.map { URL(fileURLWithPath: $0) } + Self.builtBinaries()
            )
            for report in reports.prefix(max(last, 1)) {
                let data = try crashes.read(report)
                let file = directory.appending(path: (report.path as NSString).lastPathComponent)
                try data.write(to: file)
                d.out.print("== \(report.path) → \(file.path)")
                guard report.path.hasSuffix(".ips"), let parsed = try? CrashReport(data) else {
                    d.out.print("(not an .ips report; saved as is)\n")
                    continue
                }
                let resolved = await symbolicator.resolve(parsed, allThreads: allThreads)
                let text = parsed.render(allThreads: allThreads, resolved: resolved)
                try Data(text.utf8).write(to: file.appendingPathExtension("txt"))
                d.out.print(text + "\n")
            }
            if symbolicator.systemRoot == nil {
                d.out.print("System frames without names: `xtool symbols` downloads the device's libraries.")
            }
        }

        if clear {
            for report in reports { try? crashes.remove(report) }
            d.out.print("Deleted \(reports.count) report(s) from the device.")
        }
    }

    /// Executables inside the .app and .framework bundles under ./xtool.
    static func builtBinaries() -> [URL] {
        let root = URL(fileURLWithPath: "xtool", isDirectory: true)
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return []
        }
        var found: [URL] = []
        for case let url as URL in walker {
            let parent = url.deletingLastPathComponent()
            let bundle = parent.pathExtension
            guard bundle == "app" || bundle == "framework" else { continue }
            if url.lastPathComponent == parent.deletingPathExtension().lastPathComponent {
                found.append(url)
            }
        }
        return found
    }
}
