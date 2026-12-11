import Foundation
import Dependencies
import XKit
import XUtils
import SwiftyMobileDevice

/// System library symbols for a device's iOS build, laid out like Xcode's
/// `iOS DeviceSupport/<version> (<build>)/Symbols`: the dylibs of the device's dyld shared cache
/// at their install paths (`System/Library/Frameworks/UIKit.framework/UIKit`, `usr/lib/...`).
///
/// With them as lldb's `--sysroot`, lldb reads system libraries from disk instead of device
/// memory: the first breakpoint comes much sooner and system frames get their names.
enum DeviceSymbols {
    /// `<persistent>/DeviceSupport/<version> (<build>)/Symbols`.
    static func directory(version: String, build: String) -> URL {
        d.persistentDirectory.appending(path: "DeviceSupport/\(version) (\(build))/Symbols", directoryHint: .isDirectory)
    }

    /// The symbols directory for the iOS build `device` runs, and whether it has been set up.
    /// nil if the device's build can't be read.
    static func lookup(for device: Device) -> (directory: URL, isInstalled: Bool)? {
        guard let lockdown = try? LockdownClient(device: device, label: "xtool-symbols", performHandshake: false),
              let version = try? lockdown.value(ofType: String.self, forDomain: nil, key: "ProductVersion"),
              let build = try? lockdown.value(ofType: String.self, forDomain: nil, key: "BuildVersion") else {
            return nil
        }
        let directory = directory(version: version, build: build)
        let marker = directory.appending(path: "usr/lib/libSystem.B.dylib")
        return (directory, FileManager.default.fileExists(atPath: marker.path))
    }

    /// lldb's platform selection, with the symbols as sysroot when there are any.
    static func platformCommand(sysroot: URL?) -> String {
        guard let sysroot else { return "platform select remote-ios" }
        // lldb takes forward slashes on Windows too, and they need no escaping.
        let path = sysroot.path.replacingOccurrences(of: "\\", with: "/")
        return "platform select remote-ios --sysroot \"\(path)\""
    }
}
