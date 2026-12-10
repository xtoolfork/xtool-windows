import Foundation

#if XTL_IDEVICE
internal import Idevice
#endif

/// Runs XCTest bundles on a device through testmanagerd (swift-idevice, `XTL_IDEVICE=1`).
///
/// The tests run inside an installed runner app: an XCTRunner copy whose executable is named
/// `<Tests>-Runner`, with the test bundle in `PlugIns/<Tests>.xctest`.
public enum DeviceTestRunner {
    public struct Event: Sendable {
        public enum Kind: String, Sendable {
            case planStarted, planFinished, suiteStarted, suiteFinished
            case caseStarted, caseFinished, caseFailed, log, error
        }

        public var kind: Kind
        public var suite: String?
        public var testClass: String?
        public var method: String?
        /// For `caseFinished`: passed, failed or skipped.
        public var status: String?
        public var message: String?
        public var file: String?
        public var line: Int?
        public var duration: Double?
        public var runCount: Int?
        public var failures: Int?
        public var skipped: Int?
    }

    public static var isAvailable: Bool { CoreDeviceSession.isAvailable }

    /// Runs the tests of the installed runner app `runnerBundleID` on the device `udid` until the
    /// test plan ends. `onlyTesting` takes `Class/method` or `Class` identifiers. Returns the
    /// number of failed test cases.
    @concurrent
    public static func run(
        udid: String,
        runnerBundleID: String,
        targetBundleID: String? = nil,
        onlyTesting: [String]? = nil,
        timeoutSeconds: UInt32 = 0,
        onEvent: @escaping @Sendable (Event) -> Void
    ) async throws -> Int {
        #if XTL_IDEVICE
        do {
            return try XCTestRun.run(
                udid: udid,
                runnerBundleID: runnerBundleID,
                targetBundleID: targetBundleID,
                onlyTesting: onlyTesting,
                timeoutSeconds: timeoutSeconds
            ) { event in
                guard let kind = Event.Kind(rawValue: event.event.rawValue) else { return }
                onEvent(Event(
                    kind: kind, suite: event.suite, testClass: event.class, method: event.method,
                    status: event.status, message: event.message, file: event.file, line: event.line,
                    duration: event.duration, runCount: event.runCount, failures: event.failures,
                    skipped: event.skipped
                ))
            }
        } catch let error as IdeviceError {
            throw DeviceTestRunnerError(message: error.message)
        }
        #else
        throw CoreDeviceSession.Unavailable()
        #endif
    }
}

public struct DeviceTestRunnerError: Error, CustomStringConvertible {
    public var message: String
    public var description: String { message }
}
