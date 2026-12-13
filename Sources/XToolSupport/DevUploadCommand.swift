import Foundation
import ArgumentParser
import XCLIUtils
import XKit
import XUtils

struct DevUploadCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "upload",
        abstract: "Upload the app to App Store Connect (TestFlight)",
        discussion: """
        Builds the app in the release configuration, signs it for the App Store (a distribution \
        certificate and an App Store provisioning profile, created as needed), packages it as an \
        .ipa and uploads it through the App Store Connect API. The build then shows up in \
        TestFlight once Apple has processed it.

        Needs a paid Apple Developer team, `xtool auth` with an App Store Connect API key \
        (role App Manager or Admin), and the app created in App Store Connect with the same \
        bundle ID. Each upload needs a new build number (CFBundleVersion).
        """
    )

    @OptionGroup var packOptions: PackOperation.BuildOptions

    @Option(help: "Upload this already signed .ipa instead of building one")
    var ipa: String?

    @Flag(help: "Don't wait for App Store Connect to finish processing the upload")
    var noWait = false

    func run() async throws {
        guard case .appStoreConnect(let key) = try AuthToken.saved() else {
            throw Console.Error("""
            Uploading needs an App Store Connect API key: log in with `xtool auth login` and choose \
            the API key method (App Store Connect → Users and Access → Integrations → Team Keys).
            """)
        }
        let token = AuthToken.appStoreConnect(key)

        let ipaURL: URL
        if let ipa {
            ipaURL = URL(filePath: ipa).absoluteURL
        } else {
            // App Store builds are release builds.
            var options = packOptions
            options.configuration = .release
            let app = try await PackOperation(buildOptions: options).run().url
            let installDelegate = XToolInstallerDelegate()
            let installer = IntegratedInstaller(auth: token.authData(), delegate: installDelegate)
            do {
                try await installer.signInPlace(app: app, distribution: true)
                await installDelegate.finish()
                d.out.print()
            } catch {
                await installDelegate.finish()
                throw error
            }
            ipaURL = try await DevBuildCommand.packageIPA(app: app)
            d.out.print("Wrote to \(ipaURL.path)")
        }

        let info = try Self.appInfo(ipa: ipaURL)
        d.out.print("Uploading \(info.bundleID) \(info.version) (\(info.build))")
        let uploader = AppStoreBuildUploader(key: .init(id: key.id, issuerID: key.issuerID, pem: key.pem))
        let appID = try await uploader.appID(bundleID: info.bundleID)
        let uploadID = try await uploader.upload(
            ipa: ipaURL, appID: appID, version: info.version, buildNumber: info.build
        ) { progress in
            d.out.print("\rUploading... \(Int(progress * 100))%", terminator: "")
        }
        d.out.print("\nUploaded (build upload \(uploadID)).")
        if noWait { return }

        d.out.print("Waiting for App Store Connect to process the build...")
        let deadline = Date().addingTimeInterval(60 * 60)
        while Date() < deadline {
            let status = try await uploader.status(uploadID: uploadID)
            for warning in status.warnings { d.out.print("warning: \(warning)") }
            switch status.state {
            case .complete:
                d.out.print("Processed: the build is in App Store Connect and TestFlight.")
                return
            case .failed:
                for error in status.errors { d.out.print("error: \(error)") }
                throw Console.Error("App Store Connect rejected the build.")
            case .awaitingUpload, .processing, nil:
                try await Task.sleep(for: .seconds(20))
            }
        }
        d.out.print("Still processing after an hour; check App Store Connect.")
    }

    /// Bundle ID, version and build number from the app in `Payload/` of `ipa`.
    static func appInfo(ipa: URL) throws -> (bundleID: String, version: String, build: String) {
        let directory = try TemporaryDirectory(name: "ipa-info")
        try Self.unzip(ipa, to: directory.url)
        let payload = directory.url.appending(path: "Payload")
        guard let app = try FileManager.default.contentsOfDirectory(atPath: payload.path)
            .first(where: { $0.hasSuffix(".app") }),
            let info = NSDictionary(contentsOf: payload.appending(path: "\(app)/Info.plist")),
            let bundleID = info["CFBundleIdentifier"] as? String,
            let version = info["CFBundleShortVersionString"] as? String,
            let build = info["CFBundleVersion"] as? String
        else {
            throw Console.Error("\(ipa.lastPathComponent) has no app with CFBundleIdentifier, CFBundleShortVersionString and CFBundleVersion")
        }
        return (bundleID, version, build)
    }

    private static func unzip(_ archive: URL, to directory: URL) throws {
        #if os(Windows)
        // tar (bsdtar) ships with Windows and reads zip archives.
        let systemRoot = ProcessInfo.processInfo.environment.first {
            $0.key.uppercased() == "SYSTEMROOT"
        }?.value ?? #"C:\Windows"#
        let tool = "\(systemRoot)\\System32\\tar.exe"
        let arguments = ["-xf", archive.path, "-C", directory.path, "*/Info.plist"]
        #else
        let tool = "/usr/bin/unzip"
        let arguments = ["-q", archive.path, "Payload/*.app/Info.plist", "-d", directory.path]
        #endif
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Console.Error("Could not read \(archive.lastPathComponent)")
        }
    }
}
