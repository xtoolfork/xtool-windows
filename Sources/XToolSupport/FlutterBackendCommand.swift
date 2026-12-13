import Foundation
import ArgumentParser
import Dependencies
import Subprocess
import XCLIUtils
import XKit
import XPIF
import XUtils

/// Flutter's iOS Runner project builds Dart through two script phases,
/// `xcode_backend.sh build` (before compiling: App.framework and Flutter.framework into
/// BUILT_PRODUCTS_DIR) and `xcode_backend.sh embed_and_thin` (both frameworks into the app).
/// Flutter's own backend needs macOS (xcrun clang, codesign, its iOS engine cache), so away from
/// macOS xtool runs these phases itself: Flutter's platform-independent bundle build for the Dart
/// kernel and assets, a stub App binary from the SDK's clang, the engine's Flutter.framework.
///
/// Profile and release AOT-compile the Dart kernel for iOS via `gen_snapshot` (pointed to by
/// `XTOOL_GEN_SNAPSHOT` on hosts where Flutter doesn't bundle an iOS `gen_snapshot`).
struct FlutterBackendCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "flutter-backend",
        abstract: "Run a Flutter Runner build phase (used in place of xcode_backend.sh)",
        shouldDisplay: false
    )

    @Argument(help: "build or embed_and_thin")
    var action: String

    @Argument(help: "ignored (Flutter passes the platform)")
    var platform: String?

    func run() async throws {
        let backend = try FlutterBackend(environment: ProcessInfo.processInfo.environment)
        switch action {
        case "build":
            try await backend.build()
        case "embed", "embed_and_thin":
            try backend.embed()
        case "thin", "prepare", "test_vm_service_bonjour_service":
            return
        default:
            throw Console.Error("flutter-backend: unknown action '\(action)'")
        }
    }

    /// Points the Flutter script phases of `workspace` at `xtool flutter-backend`.
    static func redirectScripts(in workspace: inout XPIF.Workspace) {
        guard let executable = Bundle.main.executablePath ?? CommandLine.arguments.first else { return }
        // Script phases run in sh, which takes forward slashes.
        let xtool = executable.replacingOccurrences(of: "\\", with: "/")
        for project in workspace.projects.indices {
            for target in workspace.projects[project].targets.indices {
                for phase in workspace.projects[project].targets[target].common.buildPhases.indices {
                    guard case .shellScript(var script) = workspace.projects[project].targets[target].common.buildPhases[phase],
                          let action = backendAction(in: script.scriptContents) else { continue }
                    script.scriptContents = "\"\(xtool)\" flutter-backend \(action)\n"
                    workspace.projects[project].targets[target].common.buildPhases[phase] = .shellScript(script)
                }
            }
        }
    }

    /// The action of a script calling Flutter's `xcode_backend.sh` (e.g. `build`), if it does.
    static func backendAction(in script: String) -> String? {
        guard let range = script.range(of: "flutter_tools/bin/xcode_backend.sh") else { return nil }
        let rest = script[range.upperBound...].drop { $0 == "\"" || $0 == "'" || $0 == " " }
        let action = rest.prefix { $0.isLetter || $0 == "_" }
        return action.isEmpty ? nil : String(action)
    }
}

struct FlutterBackend {
    enum Mode: String {
        case debug, profile, release

        /// The directory under a revision in Flutter's artifact storage that holds this mode's
        /// engine (its Flutter.framework differs: debug carries the JIT runtime, the others don't).
        var engineArtifact: String {
            switch self {
            case .debug: "ios"
            case .profile: "ios-profile"
            case .release: "ios-release"
            }
        }

        /// The `flutter build bundle` flag that compiles the Dart kernel for this mode.
        var bundleFlag: String {
            switch self {
            case .debug: "--debug"
            case .profile: "--profile"
            case .release: "--release"
            }
        }
    }

    let environment: [String: String]
    let flutterRoot: URL
    let applicationPath: URL
    let mode: Mode

    init(environment: [String: String]) throws {
        self.environment = environment
        guard let root = environment["FLUTTER_ROOT"], let app = environment["FLUTTER_APPLICATION_PATH"] else {
            throw Console.Error("""
            FLUTTER_ROOT or FLUTTER_APPLICATION_PATH is not set. Run `flutter pub get` in the Flutter \
            project to generate ios/Flutter/Generated.xcconfig.
            """)
        }
        flutterRoot = URL(filePath: root, directoryHint: .isDirectory)
        applicationPath = URL(filePath: app, directoryHint: .isDirectory)
        let configuration = (environment["FLUTTER_BUILD_MODE"] ?? environment["CONFIGURATION"] ?? "debug").lowercased()
        guard let mode = [Mode.debug, .profile, .release].first(where: { configuration.contains($0.rawValue) }) else {
            throw Console.Error("Unknown Flutter build mode '\(configuration)'. Set FLUTTER_BUILD_MODE to debug, profile or release.")
        }
        self.mode = mode
    }

    private func setting(_ name: String) throws -> String {
        guard let value = environment[name], !value.isEmpty else {
            throw Console.Error("flutter-backend: build setting \(name) is not set")
        }
        return value
    }

    // MARK: - build

    func build() async throws {
        switch mode {
        case .debug: try await buildDebug()
        case .profile, .release: try await buildAOT()
        }
    }

    /// Debug: the Dart code runs from the kernel in flutter_assets, so App.framework only needs a
    /// stub binary that links, and the engine is the JIT Flutter.framework.
    private func buildDebug() async throws {
        let builtProducts = URL(filePath: try setting("BUILT_PRODUCTS_DIR"), directoryHint: .isDirectory)
        let engine = try await engineFramework()

        let appFramework = builtProducts.appending(path: "App.framework")
        try? FileManager.default.removeItem(at: appFramework)
        try FileManager.default.createDirectory(at: appFramework, withIntermediateDirectories: true)
        try await buildBundle(into: appFramework.appending(path: "flutter_assets"))
        try await buildStubBinary(at: appFramework.appending(path: "App"))
        try writeAppInfo(to: appFramework.appending(path: "Info.plist"))

        let flutterFramework = builtProducts.appending(path: "Flutter.framework")
        try? FileManager.default.removeItem(at: flutterFramework)
        try FileManager.default.copyItem(at: engine, to: flutterFramework)
    }

    /// Profile and release: ahead-of-time compile the Dart kernel into App.framework's binary with
    /// gen_snapshot, then the engine's matching (non-JIT) Flutter.framework. gen_snapshot emits iOS
    /// assembly, which clang turns into the dylib; Flutter ships it only for macOS, so away from
    /// macOS it comes from XTOOL_GEN_SNAPSHOT (see `locateGenSnapshot`).
    private func buildAOT() async throws {
        let genSnapshot = try locateGenSnapshot()
        let builtProducts = URL(filePath: try setting("BUILT_PRODUCTS_DIR"), directoryHint: .isDirectory)
        let engine = try await engineFramework()

        let appFramework = builtProducts.appending(path: "App.framework")
        try? FileManager.default.removeItem(at: appFramework)
        try FileManager.default.createDirectory(at: appFramework, withIntermediateDirectories: true)

        let assets = appFramework.appending(path: "flutter_assets")
        try await buildBundle(into: assets)

        let kernel = assets.appending(path: "kernel_blob.bin")
        guard FileManager.default.fileExists(atPath: kernel.path) else {
            throw Console.Error("""
            Flutter produced no Dart kernel at \(kernel.path); cannot AOT compile. The Flutter tool \
            may build \(mode.rawValue) bundles differently in this version.
            """)
        }

        let assembly = builtProducts.appending(path: "snapshot_assembly.S")
        try? FileManager.default.removeItem(at: assembly)
        d.out.print("Compiling Dart to native code (\(mode.rawValue))...")
        try await runTool((.path(FilePath(genSnapshot.path)), [
            "--deterministic", "--snapshot_kind=app-aot-assembly", "--assembly=\(assembly.path)", kernel.path,
        ]), in: builtProducts, name: "gen_snapshot")

        try await assembleApp(assembly: assembly, output: appFramework.appending(path: "App"))
        try? FileManager.default.removeItem(at: assembly)
        // Release and profile apps run from the AOT binary; the kernel is not shipped.
        try? FileManager.default.removeItem(at: kernel)
        try writeAppInfo(to: appFramework.appending(path: "Info.plist"))

        let flutterFramework = builtProducts.appending(path: "Flutter.framework")
        try? FileManager.default.removeItem(at: flutterFramework)
        try FileManager.default.copyItem(at: engine, to: flutterFramework)
    }

    /// gen_snapshot for this host that targets iOS arm64 and matches this Flutter's engine. Flutter
    /// ships it only for macOS; elsewhere set XTOOL_GEN_SNAPSHOT to that binary, or to a directory
    /// holding `<mode>/gen_snapshot[.exe]` or `gen_snapshot[.exe]` (per-Flutter-release prebuilds
    /// exist, e.g. github.com/Abdelrahman1atef/xcross-compilers).
    private func locateGenSnapshot() throws -> URL {
        #if os(Windows)
        let exeName = "gen_snapshot.exe"
        #else
        let exeName = "gen_snapshot"
        #endif
        guard let raw = environment["XTOOL_GEN_SNAPSHOT"], !raw.isEmpty else {
            let revision = (try? engineRevision()) ?? "this Flutter's engine revision"
            throw Console.Error("""
            Flutter \(mode.rawValue) builds for iOS need Dart's AOT compiler (gen_snapshot), which \
            Flutter ships only for macOS. Set XTOOL_GEN_SNAPSHOT to a gen_snapshot built for this \
            host that targets iOS arm64 and matches engine \(revision). Prebuilt per Flutter release: \
            https://github.com/Abdelrahman1atef/xcross-compilers
            """)
        }
        let base = URL(filePath: raw, directoryHint: .checkFileSystem)
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: base.path, isDirectory: &isDirectory)
        let candidates: [URL] = exists && isDirectory.boolValue
            ? [base.appending(path: mode.rawValue).appending(path: exeName), base.appending(path: exeName)]
            : [base]
        guard let found = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            throw Console.Error("XTOOL_GEN_SNAPSHOT (\(raw)) has no \(exeName) for \(mode.rawValue).")
        }
        return found
    }

    /// Assembles gen_snapshot's output into App.framework's binary with clang, targeting iOS arm64.
    private func assembleApp(assembly: URL, output: URL) async throws {
        let sdk = try setting("SDKROOT")
        let minimum = environment["IPHONEOS_DEPLOYMENT_TARGET"].flatMap { $0.isEmpty ? nil : $0 } ?? "13.0"
        let linkerPath = environment["ALTERNATE_LINKER_PATH"].flatMap { $0.isEmpty ? nil : ["--ld-path=\($0)"] } ?? []
        try await runTool((.name("clang"), [
            "-x", "assembler", "-target", "arm64-apple-ios\(minimum)", "-isysroot", sdk,
            "-dynamiclib", "-fuse-ld=lld", "-fapplication-extension",
        ] + linkerPath + [
            "-Xlinker", "-rpath", "-Xlinker", "@executable_path/Frameworks",
            "-Xlinker", "-rpath", "-Xlinker", "@loader_path/Frameworks",
            "-install_name", "@rpath/App.framework/App",
            "-o", output.path, assembly.path,
        ]), in: output.deletingLastPathComponent(), name: "clang (App.framework)")
    }

    /// Dart kernel (`kernel_blob.bin`), the VM snapshot data and the assets, through Flutter's
    /// host-independent bundle build.
    private func buildBundle(into assets: URL) async throws {
        let target = environment["FLUTTER_TARGET"].flatMap { $0.isEmpty ? nil : $0 } ?? "lib/main.dart"
        var arguments = [
            "build", "bundle", mode.bundleFlag, "--target-platform=ios", "--target=\(target)",
            "--asset-dir=\(assets.path)",
        ]
        if environment["TRACK_WIDGET_CREATION"]?.lowercased() == "true" {
            arguments.append("--track-widget-creation")
        } else {
            arguments.append("--no-track-widget-creation")
        }
        if let config = environment["PACKAGE_CONFIG"], !config.isEmpty {
            arguments.append("--packages=\(config)")
        }
        // Xcode passes dart defines base64-encoded and comma-separated.
        for encoded in (environment["DART_DEFINES"] ?? "").split(separator: ",") {
            guard let data = Data(base64Encoded: String(encoded)),
                  let define = String(data: data, encoding: .utf8) else { continue }
            arguments.append("--dart-define=\(define)")
        }
        d.out.print("Building Flutter assets and Dart kernel...")
        // Flutter's tool refuses build settings it sets itself (e.g. FLUTTER_BUILD_NAME) in its environment.
        var toolEnvironment = ProcessInfo.processInfo.environment.filter { key, _ in
            !key.uppercased().hasPrefix("FLUTTER_") || key.uppercased() == "FLUTTER_ROOT"
        }
        #if os(Windows)
        // swift-build's script phase PATH omits System32 and Git; flutter_tools needs `where.exe`,
        // `powershell.exe`, and `git.exe` on PATH.
        let systemRoot = toolEnvironment.first { $0.key.uppercased() == "SYSTEMROOT" }?.value ?? #"C:\Windows"#
        let programFiles = toolEnvironment.first { $0.key.uppercased() == "PROGRAMFILES" }?.value ?? #"C:\Program Files"#
        let pathKey = toolEnvironment.keys.first { $0.uppercased() == "PATH" } ?? "Path"
        let currentPath = toolEnvironment[pathKey] ?? ""
        let candidateDirs = [
            "\(systemRoot)\\System32",
            "\(systemRoot)\\System32\\WindowsPowerShell\\v1.0",
            systemRoot,
            "\(programFiles)\\Git\\cmd",
            "\(programFiles)\\Git\\bin",
        ].filter { FileManager.default.fileExists(atPath: $0) }
        let missingDirs = candidateDirs.filter { dir in
            !currentPath.split(separator: ";").contains { $0.caseInsensitiveCompare(dir) == .orderedSame }
        }
        if !missingDirs.isEmpty {
            let suffix = missingDirs.joined(separator: ";")
            toolEnvironment[pathKey] = currentPath.isEmpty ? suffix : "\(currentPath);\(suffix)"
        }
        #endif
        try await runTool(
            try flutterCommand(arguments), in: applicationPath, name: "flutter build bundle",
            environment: .custom(Dictionary(toolEnvironment.compactMap { key, value in
                Environment.Key(rawValue: key).map { ($0, value) }
            }, uniquingKeysWith: { first, _ in first }))
        )
    }

    private func flutterCommand(_ arguments: [String]) throws -> (Executable, [String]) {
        #if os(Windows)
        // What flutter.bat ends with, without cmd's quoting: the Dart SDK runs the tool's snapshot,
        // which any earlier `flutter` command (e.g. `flutter pub get`) has built.
        let dart = flutterRoot.appending(path: "bin/cache/dart-sdk/bin/dart.exe")
        let snapshot = flutterRoot.appending(path: "bin/cache/flutter_tools.snapshot")
        let packages = flutterRoot.appending(path: "packages/flutter_tools/.dart_tool/package_config.json")
        guard FileManager.default.fileExists(atPath: dart.path),
              FileManager.default.fileExists(atPath: snapshot.path) else {
            throw Console.Error("Flutter's tool is not set up yet: run `flutter pub get` in the Flutter project first.")
        }
        return (.path(FilePath(dart.path)), ["--packages=\(packages.path)", snapshot.path] + arguments)
        #else
        return (.path(FilePath(flutterRoot.appending(path: "bin/flutter").path)), arguments)
        #endif
    }

    /// App.framework's binary in debug only has to exist and link: the Dart code runs from the
    /// kernel in flutter_assets. Flutter compiles the same trivial constant.
    private func buildStubBinary(at output: URL) async throws {
        let sdk = try setting("SDKROOT")
        let minimum = environment["IPHONEOS_DEPLOYMENT_TARGET"].flatMap { $0.isEmpty ? nil : $0 } ?? "13.0"
        let source = output.deletingLastPathComponent().appending(path: "xtool_flutter_stub.c")
        try "static const int Moo = 88;\n".write(to: source, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: source) }
        // The SDK toolset's ld64.lld links for iOS; the host toolchain's may not.
        let linkerPath = environment["ALTERNATE_LINKER_PATH"].flatMap { $0.isEmpty ? nil : ["--ld-path=\($0)"] } ?? []
        try await runTool((.name("clang"), [
            "-x", "c", "-target", "arm64-apple-ios\(minimum)", "-isysroot", sdk,
            "-dynamiclib", "-fuse-ld=lld", "-fapplication-extension",
        ] + linkerPath + [
            "-Xlinker", "-rpath", "-Xlinker", "@executable_path/Frameworks",
            "-Xlinker", "-rpath", "-Xlinker", "@loader_path/Frameworks",
            "-install_name", "@rpath/App.framework/App",
            "-o", output.path, source.path,
        ]), in: output.deletingLastPathComponent(), name: "clang (App.framework)")
    }

    private func writeAppInfo(to destination: URL) throws {
        let template = environment["SRCROOT"].map {
            URL(filePath: $0, directoryHint: .isDirectory).appending(path: "Flutter/AppFrameworkInfo.plist")
        }
        if let template, let info = NSMutableDictionary(contentsOf: template) {
            info["MinimumOSVersion"] = info["MinimumOSVersion"] ?? environment["IPHONEOS_DEPLOYMENT_TARGET"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: destination)
            return
        }
        let info: [String: Any] = [
            "CFBundleDevelopmentRegion": "en",
            "CFBundleExecutable": "App",
            "CFBundleIdentifier": "io.flutter.flutter.app",
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleName": "App",
            "CFBundlePackageType": "FMWK",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1.0",
            "MinimumOSVersion": environment["IPHONEOS_DEPLOYMENT_TARGET"] ?? "13.0",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: destination)
    }

    // MARK: - engine

    /// The device slice of the engine's Flutter.xcframework for this Flutter's engine revision,
    /// downloaded once from Flutter's artifact storage.
    /// The engine revision this Flutter pins, which the engine download and gen_snapshot must match.
    private func engineRevision() throws -> String {
        let versionFile = flutterRoot.appending(path: "bin/internal/engine.version")
        guard let revision = try? String(contentsOf: versionFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), !revision.isEmpty else {
            throw Console.Error("Could not read the Flutter engine revision from \(versionFile.path)")
        }
        return revision
    }

    private func engineFramework() async throws -> URL {
        let revision = try engineRevision()
        let artifact = mode.engineArtifact
        let directory = d.persistentDirectory.appending(path: "flutter-engine/\(revision)/\(artifact)")
        let framework = directory.appending(path: "Flutter.xcframework/ios-arm64/Flutter.framework")
        if FileManager.default.fileExists(atPath: framework.appending(path: "Flutter").path) {
            return framework
        }

        d.out.print("Downloading the Flutter engine for iOS (\(artifact), \(revision.prefix(10)))...")
        let url = URL(string: "https://storage.googleapis.com/flutter_infra_release/flutter/\(revision)/\(artifact)/artifacts.zip")!
        let (_, body) = try await d.httpClient.makeRequest(HTTPRequest(url: url))
        let staging = directory.deletingLastPathComponent().appending(path: "ios.staging")
        try? FileManager.default.removeItem(at: staging)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let archive = staging.appending(path: "artifacts.zip")
        try body.write(to: archive)
        try await d.zipCompressor.decompress(archive, staging.appending(path: "contents"), { _ in })
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.moveItem(at: staging.appending(path: "contents"), to: directory)
        try? FileManager.default.removeItem(at: staging)
        guard FileManager.default.fileExists(atPath: framework.appending(path: "Flutter").path) else {
            throw Console.Error("The Flutter engine download has no \(framework.path)")
        }
        return framework
    }

    // MARK: - embed

    /// Copies App.framework and Flutter.framework into the app, and declares the Dart VM
    /// service's Bonjour service so `flutter attach` can find a debug app.
    func embed() throws {
        let builtProducts = URL(filePath: try setting("BUILT_PRODUCTS_DIR"), directoryHint: .isDirectory)
        let targetBuild = URL(filePath: try setting("TARGET_BUILD_DIR"), directoryHint: .isDirectory)
        let frameworks = targetBuild.appending(path: try setting("FRAMEWORKS_FOLDER_PATH"))
        try FileManager.default.createDirectory(at: frameworks, withIntermediateDirectories: true)
        for name in ["App.framework", "Flutter.framework"] {
            let source = builtProducts.appending(path: name)
            guard FileManager.default.fileExists(atPath: source.path) else {
                throw Console.Error("\(source.path) is missing; the Flutter build phase should have created it.")
            }
            let destination = frameworks.appending(path: name)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.copyItem(at: source, to: destination)
        }

        guard mode == .debug, let infoPath = environment["INFOPLIST_PATH"], !infoPath.isEmpty else { return }
        let infoURL = targetBuild.appending(path: infoPath)
        guard let data = try? Data(contentsOf: infoURL) else { return }
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard var info = try PropertyListSerialization.propertyList(from: data, format: &format) as? [String: Any] else {
            return
        }
        var services = info["NSBonjourServices"] as? [String] ?? []
        if !services.contains("_dartVmService._tcp") { services.append("_dartVmService._tcp") }
        info["NSBonjourServices"] = services
        if info["NSLocalNetworkUsageDescription"] == nil {
            info["NSLocalNetworkUsageDescription"] = """
            Allow Flutter tools on your computer to connect and debug your application. \
            This prompt will not appear on release builds.
            """
        }
        try PropertyListSerialization.data(fromPropertyList: info, format: format, options: 0).write(to: infoURL)
    }

    // MARK: -

    private func runTool(
        _ command: (Executable, [String]), in directory: URL, name: String, environment: Environment = .inherit
    ) async throws {
        let result = try await Subprocess.run(
            command.0,
            arguments: Arguments(command.1),
            environment: environment,
            workingDirectory: FilePath(directory.path),
            output: .string(limit: .max),
            error: .string(limit: .max)
        )
        let output = [result.standardOutput, result.standardError].compactMap { $0 }
            .filter { !$0.isEmpty }.joined(separator: "\n")
        guard result.terminationStatus.isSuccess else {
            throw Console.Error("\(name) failed:\n\(output)")
        }
    }
}
