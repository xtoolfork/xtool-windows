import Foundation
import ArgumentParser
import Dependencies
import XCLIUtils
import XKit
import XUtils

struct DevTestCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "test",
        abstract: "Build and run XCTest tests on a device",
        discussion: """
        Builds the project's test bundles (SwiftPM test targets, Xcode unit test targets without a \
        host app), wraps each in an XCTest runner app, installs it and runs it on the device. \
        Exits with a failure if any test fails.
        """
    )

    @OptionGroup var packOptions: PackOperation.BuildOptions

    @Option(
        name: .customLong("target"),
        help: "Test target to run (repeatable; default: all)"
    ) var targets: [String] = []

    @Option(
        name: .customLong("only-testing"),
        help: "Test to run, as Class or Class/method (repeatable)"
    ) var onlyTesting: [String] = []

    @Flag(help: "Only build the test runners, without installing or running them")
    var buildOnly = false

    @Option(help: "Give up after this many seconds (default: no limit)")
    var timeout: UInt32 = 0

    @OptionGroup var connectionOptions: ConnectionOptions

    func run() async throws {
        let project = try await XToolProject.discover(start: URL(filePath: "."))
        try await EnsureSDKOperation(quiet: true).run()
        let description = try await withDependencies {
            $0.swiftPMPIFDumper.disableManifestSandbox = packOptions.disableSandbox
        } operation: {
            try await project.describe(
                configuration: packOptions.configuration,
                triple: PackOperation.defaultTriple,
                scheme: packOptions.scheme
            )
        }
        let coordinator = try await BuildCoordinator(description: description)
        defer { await coordinator.close() }

        var tests = await coordinator.testTargets(named: targets.isEmpty ? nil : targets)
        // Unless asked for by name, UI test targets (not supported yet) are skipped.
        if targets.isEmpty {
            for uiTest in tests where uiTest.isUITest {
                d.out.print("Skipping UI test target \(uiTest.name): only unit tests are supported so far.", stream: .stderr)
            }
            tests.removeAll(where: { $0.isUITest })
        }
        guard !tests.isEmpty else {
            throw Console.Error(targets.isEmpty
                ? "No test targets in the project."
                : "No test targets named \(targets.joined(separator: ", ")).")
        }
        if let uiTest = tests.first(where: \.isUITest) {
            throw Console.Error("\(uiTest.name) is a UI test target; only unit tests are supported so far.")
        }

        let build = ProjectBuildOperation(buildCoordinator: coordinator, verbose: packOptions.verbose)
        try await build.perform(coordinator.createBuildOperation(targets: tests.map(\.guid)))
        d.out.print()

        let sdk = try DarwinSDK.current().orThrow(Console.Error("Darwin SDK not installed"))
        var runners: [(name: String, url: URL)] = []
        for test in tests {
            let bundle = try await coordinator.builtProduct(of: test.guid)
            let runner = try XCTestRunnerAssembler(sdk: sdk).assemble(
                testBundle: bundle, into: URL(filePath: "xtool").absoluteURL
            )
            d.out.print("Wrote to \(runner.path)")
            runners.append((test.name, runner))
        }
        if buildOnly { return }

        guard DeviceTestRunner.isAvailable else { throw CoreDeviceSession.Unavailable() }
        let token = try AuthToken.saved()
        let client = try await connectionOptions.client()
        var failed = 0
        for runner in runners {
            d.out.print("Installing \(runner.name) to device: \(client.deviceName) (udid: \(client.udid))")
            let installDelegate = XToolInstallerDelegate()
            let installer = IntegratedInstaller(auth: token.authData(), delegate: installDelegate)
            let bundleID: String
            do {
                bundleID = try await installer.install(
                    app: runner.url,
                    udid: client.udid,
                    lookupMode: .only(client.connectionType),
                    configureDevice: false,
                )
                await installDelegate.finish()
                d.out.print()
            } catch {
                await installDelegate.finish()
                throw error
            }

            d.out.print("Running \(runner.name)")
            let printer = TestEventPrinter()
            failed += try await DeviceTestRunner.run(
                udid: client.udid,
                runnerBundleID: bundleID,
                onlyTesting: onlyTesting.isEmpty ? nil : onlyTesting,
                timeoutSeconds: timeout
            ) { printer.print($0) }
        }
        if failed > 0 {
            d.out.print("\n\(failed) test\(failed == 1 ? "" : "s") failed.")
            throw ExitCode.failure
        }
        d.out.print("\nAll tests passed.")
    }
}

/// Prints test events in the style of `swift test` / xcodebuild.
private final class TestEventPrinter: Sendable {
    func print(_ event: DeviceTestRunner.Event) {
        let name = [event.testClass, event.method].compactMap { $0 }.joined(separator: ".")
        switch event.kind {
        case .suiteStarted:
            d.out.print("Test Suite '\(event.suite ?? "")' started.")
        case .suiteFinished:
            d.out.print("""
            Test Suite '\(event.suite ?? "")' finished: \(event.runCount ?? 0) tests, \
            \(event.failures ?? 0) failures, \(event.skipped ?? 0) skipped \
            (\(String(format: "%.3f", event.duration ?? 0)) seconds).
            """)
        case .caseFinished:
            let mark = switch event.status {
            case "passed": "✔"
            case "skipped": "↷"
            default: "✘"
            }
            d.out.print("\(mark) \(name) \(event.status ?? "") (\(String(format: "%.3f", event.duration ?? 0))s)")
        case .caseFailed:
            // The usual `file:line: error:` form, so editors' problem matchers pick it up.
            d.out.print("\(event.file ?? "<unknown>"):\(event.line ?? 0): error: \(name) : \(event.message ?? "")")
        case .error:
            d.out.print("error: \(event.message ?? "")")
        case .log, .planStarted, .planFinished, .caseStarted:
            break
        }
    }
}
