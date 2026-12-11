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
        abstract: "Pair a device for launching and debugging over Wi-Fi (iOS 17+)",
        discussion: """
        The device shows a PIN to type here. Over USB: afterwards, with Wi-Fi sync on (Finder or \
        iTunes "Show this iPhone when on Wi-Fi") and both on the same network, the device can be \
        unplugged. With --address there is no cable at all: the device is reached at that IP \
        (Settings > Wi-Fi > the network's (i)), and xtool keeps using it.
        """
    )

    @OptionGroup var connectionOptions: ConnectionOptions.WithoutSearchMode

    @Option(help: "Pair over Wi-Fi with the device at this IP address, without a cable")
    var address: String?

    func run() async throws {
        guard CoreDeviceSession.isAvailable else { throw Console.Error("\(CoreDeviceSession.Unavailable())") }
        if let address {
            d.out.print("Pairing with the device at \(address); unlock it and look for a PIN...", flush: true)
            let udid = try CoreDeviceSession.pairOverNetwork(address: address, pairingFile: Self.pairingFile) {
                Self.readPIN()
            }
            d.out.print("Paired with \(udid). Saved to \(Self.pairingFile(udid: udid).path)")
            return
        }
        let client = try await connectionOptions.client(searchMode: .usb)
        let file = Self.pairingFile(udid: client.udid)
        d.out.print("Pairing with \(client.deviceName); unlock it and look for a PIN...", flush: true)
        try CoreDeviceSession.pairForNetwork(udid: client.udid, pairingFile: file) {
            Self.readPIN()
        }
        d.out.print("Paired. Saved to \(file.path)")
    }

    private static func readPIN() -> String? {
        print("PIN shown on the device: ", terminator: "")
        fflush(stdout)
        return readLine(strippingNewline: true)
    }

    /// This computer's remote pairing with the device.
    static func pairingFile(udid: String) -> URL {
        d.persistentDirectory.appending(path: "remote-pairing/\(udid).plist")
    }
}
