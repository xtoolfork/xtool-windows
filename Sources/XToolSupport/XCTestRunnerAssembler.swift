import Foundation
import XCLIUtils

/// Wraps a built test bundle in an XCTest runner app, as Xcode does for device tests: a copy of
/// the platform's `XCTRunner.app` whose executable is `<Tests>-Runner`, the test bundle in
/// `PlugIns/`, and XCTest's frameworks in `Frameworks/` (a device has none of its own).
struct XCTestRunnerAssembler {
    let sdk: DarwinSDK

    private var platform: URL {
        sdk.developerDirectory.appending(path: "Platforms/iPhoneOS.platform/Developer")
    }

    func assemble(testBundle: URL, into directory: URL) throws -> URL {
        let fileManager = FileManager.default
        let template = platform.appending(path: "Library/Xcode/Agents/XCTRunner.app")
        guard fileManager.fileExists(atPath: template.path) else {
            throw Console.Error("""
            The Darwin SDK has no XCTRunner.app (\(template.path)); \
            rebuild it with this xtool (`xtool sdk remove`, then `xtool sdk install`).
            """)
        }
        let name = testBundle.deletingPathExtension().lastPathComponent
        let executable = "\(name)-Runner"
        let runner = directory.appending(path: "\(executable).app")
        try? fileManager.removeItem(at: runner)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try fileManager.copyItem(at: template, to: runner)
        try? fileManager.removeItem(at: runner.appending(path: "_CodeSignature"))

        try fileManager.moveItem(
            at: runner.appending(path: "XCTRunner"), to: runner.appending(path: executable)
        )
        let infoURL = runner.appending(path: "Info.plist")
        var info = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: infoURL), format: nil
        ) as? [String: Any] ?? [:]
        let testInfoURL = testBundle.appending(path: "Info.plist")
        guard let testBundleID = NSDictionary(contentsOf: testInfoURL)?["CFBundleIdentifier"] as? String else {
            throw Console.Error("\(testInfoURL.path) is missing or has no CFBundleIdentifier")
        }
        info["CFBundleExecutable"] = executable
        info["CFBundleName"] = executable
        info["CFBundleIdentifier"] = "\(testBundleID).xctrunner"
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: infoURL)

        let plugIns = runner.appending(path: "PlugIns")
        try fileManager.createDirectory(at: plugIns, withIntermediateDirectories: true)
        try fileManager.copyItem(at: testBundle, to: plugIns.appending(path: testBundle.lastPathComponent))

        let frameworks = runner.appending(path: "Frameworks")
        try fileManager.createDirectory(at: frameworks, withIntermediateDirectories: true)
        for (folder, suffix) in [
            ("Library/Frameworks", ".framework"),
            ("Library/PrivateFrameworks", ".framework"),
            ("usr/lib", ".dylib"),
        ] {
            let source = platform.appending(path: folder)
            for item in (try? fileManager.contentsOfDirectory(atPath: source.path)) ?? []
            where item.hasSuffix(suffix) {
                try fileManager.copyItem(at: source.appending(path: item), to: frameworks.appending(path: item))
            }
        }
        return runner
    }
}
