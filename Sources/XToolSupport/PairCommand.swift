import Foundation
import XKit
import XUtils
import XCLIUtils
import ArgumentParser

/// Pairs this computer with a device for Wi-Fi: `xtool launch` and `xtool dev run --launch/--debug`
/// then reach an iOS 17+ device over the CoreDevice tunnel on the network, without the cable.
struct PairCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "pair",
        abstract: "Pair a USB-connected device for launching and debugging over Wi-Fi (iOS 17+)",
        discussion: """
        The device shows a PIN to type here. Afterwards, with Wi-Fi sync on (Finder or iTunes \
        "Show this iPhone when on Wi-Fi") and both on the same network, the device can be unplugged.
        """
    )

    @OptionGroup var connectionOptions: ConnectionOptions.WithoutSearchMode

    func run() async throws {
        guard CoreDeviceSession.isAvailable else { throw Console.Error("\(CoreDeviceSession.Unavailable())") }
        let client = try await connectionOptions.client(searchMode: .usb)
        let file = Self.pairingFile(udid: client.udid)
        d.out.print("Pairing with \(client.deviceName); unlock it and look for a PIN...", flush: true)
        try CoreDeviceSession.pairForNetwork(udid: client.udid, pairingFile: file) {
            print("PIN shown on the device: ", terminator: "")
            fflush(stdout)
            return readLine(strippingNewline: true)
        }
        d.out.print("Paired. Saved to \(file.path)")
    }

    /// This computer's remote pairing with the device.
    static func pairingFile(udid: String) -> URL {
        d.persistentDirectory.appending(path: "remote-pairing/\(udid).plist")
    }
}
