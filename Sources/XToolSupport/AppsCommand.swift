import XUtils
import Foundation
import XKit
import SwiftyMobileDevice
import ArgumentParser

/// Lists the apps installed on a device. Marks apps that didn't come from the App Store, which is
/// useful both for development and for spotting software installed behind the user's back.
struct AppsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "apps",
        abstract: "List the apps installed on a device"
    )

    @OptionGroup var connectionOptions: ConnectionOptions

    @Flag(name: .long, help: "Include Apple's built-in system apps")
    var system = false

    @Flag(name: .long, help: "Print bundle identifiers only, one per line")
    var plain = false

    @Flag(name: .long, help: "Also print each app's signer and type")
    var details = false

    struct App: Decodable, Sendable {
        var CFBundleIdentifier: String
        var CFBundleDisplayName: String?
        var CFBundleName: String?
        var CFBundleShortVersionString: String?
        var ApplicationType: String?
        var SignerIdentity: String?

        var name: String { CFBundleDisplayName ?? CFBundleName ?? CFBundleIdentifier }
        var version: String { CFBundleShortVersionString ?? "?" }

        /// How the app got onto the device, in plain words.
        var origin: String? {
            // An App Store app is signed by Apple; a sideloaded or enterprise app carries a
            // developer/distribution SignerIdentity instead.
            guard ApplicationType != "System", ApplicationType != "Internal" else { return nil }
            guard let signer = SignerIdentity else { return nil }
            // App Store and TestFlight apps are re-signed by Apple under this identity.
            if signer == "Apple iPhone OS Application Signing" { return nil }
            if signer.hasPrefix("Apple Development") || signer.hasPrefix("iPhone Developer") {
                return "developer-signed: \(signer)"
            }
            if signer.contains("Distribution") { return "enterprise/distribution" }
            return "not App Store"
        }
    }

    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var apps: [App] = []

        func add(_ page: [App]) {
            lock.lock()
            defer { lock.unlock() }
            apps.append(contentsOf: page)
        }

        func all() -> [App] {
            lock.lock()
            defer { lock.unlock() }
            return apps
        }
    }

    func run() async throws {
        let client = try await connectionOptions.client()
        let installProxy = try InstallationProxyClient(device: client.device, label: "xtool-inst")

        let attributes = [
            "CFBundleIdentifier", "CFBundleDisplayName", "CFBundleName",
            "CFBundleShortVersionString", "ApplicationType", "SignerIdentity",
        ]

        let collector = Collector()
        try await installProxy.browse(
            resultType: App.self,
            options: .init(
                applicationType: system ? nil : "User",
                returnAttributes: attributes
            )
        ) { _, _, result in
            if case .success(let page) = result {
                collector.add(page)
            }
        }

        var apps = collector.all()
        apps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        if plain {
            for app in apps { d.out.print(app.CFBundleIdentifier) }
            return
        }

        guard !apps.isEmpty else {
            d.out.print("No apps found.")
            return
        }

        for app in apps {
            var line = "\(app.name)  (\(app.CFBundleIdentifier))  \(app.version)"
            if let origin = app.origin {
                line += "  [\(origin)]"
            }
            if details {
                line += "  type=\(app.ApplicationType ?? "-") signer=\(app.SignerIdentity ?? "-")"
            }
            d.out.print(line)
        }

        let flagged = apps.compactMap(\.origin).count
        if flagged > 0 {
            d.out.print("")
            d.out.print("\(flagged) app(s) not from the App Store (marked above).")
        }
    }
}
