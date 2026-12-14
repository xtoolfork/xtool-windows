import Foundation
import ArgumentParser
import Dependencies
import XCLIUtils
import XKit
import XUtils

/// Sees and drives a device's screen over the CoreDevice tunnel, through the developer disk
/// image's screen capture and HID services (what Xcode uses), with no app on the device.
/// Positions are fractions of the screen: 0 0 is the top left, 1 1 the bottom right.
struct ControlCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "control",
        abstract: "See and drive a device's screen: screenshots, taps, swipes, typing (iOS 17+)",
        subcommands: [
            ScreenshotCommand.self,
            StreamCommand.self,
            TapCommand.self,
            SwipeCommand.self,
            TypeCommand.self,
            ButtonCommand.self,
        ]
    )

    /// Reaches the device by IP instead of through Apple Mobile Device Service.
    struct Target: ParsableArguments {
        @Option(help: "The device's IP on Wi-Fi: talk to it directly, with this computer's lockdown pairing")
        var address: String?
    }

    /// A tunnel to the chosen device with the developer disk image mounted.
    static func session(_ options: ConnectionOptions, _ target: Target) async throws -> CoreDeviceSession {
        guard CoreDeviceSession.isAvailable else { throw Console.Error("\(CoreDeviceSession.Unavailable())") }
        let session: CoreDeviceSession
        if let address = target.address {
            session = try CoreDeviceSession(
                lockdownAddress: address, pairingRecord: CoreDeviceSession.lockdownRecord(udid: options.base.udid)
            )
        } else {
            let client = try await options.client()
            session = switch client.connectionType {
            case .usb:
                try CoreDeviceSession(udid: client.udid)
            case .network:
                try CoreDeviceSession(networkUDID: client.udid, pairingFile: PairCommand.pairingFile(udid: client.udid))
            }
        }
        if let sdk = try DarwinSDK.current(), sdk.iOSDeveloperDiskImageDirectory.dirExists {
            try session.mountDeveloperDiskImage(from: sdk.iOSDeveloperDiskImageDirectory)
        }
        return session
    }

    struct ScreenshotCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "screenshot", abstract: "Save the device's screen to an image"
        )

        @OptionGroup var connectionOptions: ConnectionOptions
        @OptionGroup var target: ControlCommand.Target

        @Option(name: .shortAndLong, help: "Output file (.png or .jpg)")
        var output = "screenshot.png"

        func run() async throws {
            let session = try await ControlCommand.session(connectionOptions, target)
            let jpeg = output.lowercased().hasSuffix(".jpg") || output.lowercased().hasSuffix(".jpeg")
            let image = try session.screenshot(jpeg: jpeg)
            try image.write(to: URL(fileURLWithPath: output))
            d.out.print("Saved \(output) (\(image.count / 1024) KB)")
        }
    }

    struct StreamCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "stream",
            abstract: "Stream continuous PNG frames over stdout and accept tap/swipe/type/button commands on stdin"
        )

        @OptionGroup var connectionOptions: ConnectionOptions
        @OptionGroup var target: ControlCommand.Target

        @Option(help: "Minimum delay between frames in milliseconds")
        var intervalMs: UInt64 = 50

        func run() async throws {
            let session = try await ControlCommand.session(connectionOptions, target)
            let lock = NSLock()

            let inputThread = Thread {
                while let raw = Swift.readLine() {
                    let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    if line.isEmpty { continue }
                    let parts = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
                    guard let cmd = parts.first else { continue }
                    lock.lock()
                    defer { lock.unlock() }
                    switch cmd {
                    case "tap" where parts.count >= 3:
                        if let x = Double(parts[1]), let y = Double(parts[2]) {
                            try? session.tap(x: x, y: y)
                        }
                    case "swipe" where parts.count >= 5:
                        if let x1 = Double(parts[1]), let y1 = Double(parts[2]),
                           let x2 = Double(parts[3]), let y2 = Double(parts[4]) {
                            try? session.swipe(from: (x1, y1), to: (x2, y2), steps: 14)
                        }
                    case "type":
                        let rest = line.dropFirst(4).trimmingCharacters(in: .whitespaces)
                        if !rest.isEmpty {
                            try? session.type(rest)
                        }
                    case "button" where parts.count >= 2:
                        if let btn = ButtonCommand.Button(rawValue: String(parts[1])) {
                            try? session.pressButton(usagePage: 0x0C, usage: btn.usage, holdMilliseconds: 100)
                        }
                    default:
                        break
                    }
                }
            }
            inputThread.start()

            d.out.print("READY", flush: true)
            while !Task.isCancelled {
                let frameData: Data? = lock.withLock {
                    try? session.screenshot(jpeg: false)
                }
                if let frameData {
                    FileHandle.standardOutput.write(Data("FRAME ".utf8))
                    FileHandle.standardOutput.write(frameData.base64EncodedData())
                    FileHandle.standardOutput.write(Data("\n".utf8))
                }
                if intervalMs > 0 {
                    try await Task.sleep(nanoseconds: intervalMs * 1_000_000)
                }
            }
        }
    }

    struct TapCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "tap", abstract: "Tap at a point (fractions of the screen, e.g. 0.5 0.9)"
        )

        @OptionGroup var connectionOptions: ConnectionOptions
        @OptionGroup var target: ControlCommand.Target
        @Argument var x: Double
        @Argument var y: Double

        func run() async throws {
            try ControlCommand.checkFractions(x, y)
            try await ControlCommand.session(connectionOptions, target).tap(x: x, y: y)
        }
    }

    struct SwipeCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "swipe", abstract: "Swipe from one point to another (fractions of the screen)"
        )

        @OptionGroup var connectionOptions: ConnectionOptions
        @OptionGroup var target: ControlCommand.Target
        @Argument var x1: Double
        @Argument var y1: Double
        @Argument var x2: Double
        @Argument var y2: Double

        @Option(help: "Touch samples along the way; more is slower")
        var steps: UInt32 = 20

        func run() async throws {
            try ControlCommand.checkFractions(x1, y1, x2, y2)
            try await ControlCommand.session(connectionOptions, target)
                .swipe(from: (x1, y1), to: (x2, y2), steps: steps)
        }
    }

    struct TypeCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "type", abstract: "Type text into the focused field (ASCII)"
        )

        @OptionGroup var connectionOptions: ConnectionOptions
        @OptionGroup var target: ControlCommand.Target
        @Argument var text: String

        func run() async throws {
            try await ControlCommand.session(connectionOptions, target).type(text)
        }
    }

    struct ButtonCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "button", abstract: "Press a hardware button"
        )

        enum Button: String, ExpressibleByArgument, CaseIterable {
            case home, lock, volumeUp = "volume-up", volumeDown = "volume-down", globe

            /// HID Consumer page usages.
            var usage: UInt32 {
                switch self {
                case .home: 0x40
                case .lock: 0x30
                case .volumeUp: 0xE9
                case .volumeDown: 0xEA
                // AC Next Keyboard Layout Select: switches the hardware keyboard layout.
                case .globe: 0x29D
                }
            }
        }

        @OptionGroup var connectionOptions: ConnectionOptions
        @OptionGroup var target: ControlCommand.Target
        @Argument(help: "home, lock, volume-up, volume-down or globe (next keyboard layout)") var button: Button

        @Option(help: "How long to hold it, in milliseconds")
        var hold: UInt64 = 100

        func run() async throws {
            try await ControlCommand.session(connectionOptions, target)
                .pressButton(usagePage: 0x0C, usage: button.usage, holdMilliseconds: hold)
        }
    }

    static func checkFractions(_ values: Double...) throws {
        guard values.allSatisfy({ (0...1).contains($0) }) else {
            throw ValidationError("Positions are fractions of the screen, from 0 to 1 (0.5 0.5 is the center)")
        }
    }
}
