import Foundation
import Testing
import XKit
@testable import XToolSupport

struct WindowsFixesTests {
    @Test func zipCompressorSetsUnixExecutableAndResourceModes() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("xtool-zip-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let appDir = root.appendingPathComponent("Payload/Demo.app", isDirectory: true)
        try FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)

        // 64-bit Mach-O little-endian magic (0xFEEDFACF).
        let binaryURL = appDir.appendingPathComponent("Demo")
        try Data([0xCF, 0xFA, 0xED, 0xFE, 0, 0, 0, 0]).write(to: binaryURL)
        #if !os(Windows)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binaryURL.path)
        #endif

        let plistURL = appDir.appendingPathComponent("Info.plist")
        try Data("<plist/>".utf8).write(to: plistURL)
        #if !os(Windows)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: plistURL.path)
        #endif

        let payloadDir = root.appendingPathComponent("Payload", isDirectory: true)
        let ipa = try await ZIPCompressor.liveValue.compress(directory: payloadDir) { _ in }
        let modes = try ZIPUnixPermissions.readUnixModes(in: ipa)

        #expect(modes["Payload/Demo.app/Demo"] == 0o100755)
        #expect(modes["Payload/Demo.app/Info.plist"] == 0o100644)
        if let dirMode = modes["Payload/Demo.app/"] {
            #expect(dirMode & 0o777 == 0o755)
        }
    }

    @Test func diskImageReadersRejectOutOfBoundsOffsets() {
        var dmg = [UInt8](repeating: 0, count: 512)
        dmg.replaceSubrange(0..<4, with: "koly".utf8)
        // Point XML offset (big-endian UInt64 at 0xD8..0xDF) past the end of the 512-byte buffer.
        dmg[0xDD] = 0x10
        dmg[0xE7] = 0x20
        #expect(throws: DeveloperDiskImages.Error.self) {
            _ = try UDIFImage.contents(of: dmg)
        }

        var hfs = [UInt8](repeating: 0, count: 1536)
        hfs[1024] = UInt8(ascii: "H")
        hfs[1025] = UInt8(ascii: "+")
        // Block size = 0 must throw instead of dividing/indexing invalid blocks.
        #expect(throws: DeveloperDiskImages.Error.self) {
            _ = try HFSPlusVolume(hfs)
        }
    }

    #if os(Windows)
    @Test func windowsPackageCheckoutsNormalizesPathsAndRepoURLs() {
        let dirURL = URL(string: "file:///D:/Projects/MyApp/.build/checkouts/Foo/")!
        #expect(WindowsPackageCheckouts.fsPath(dirURL) == "D:/Projects/MyApp/.build/checkouts/Foo")

        let checkout = URL(fileURLWithPath: #"D:\Projects\MyApp\.build\checkouts\Foo"#, isDirectory: true)
        let insideLowerDrive = URL(fileURLWithPath: #"d:\Projects\MyApp\.build\checkouts\Foo\Sources\Bar"#)
        let escaped = URL(fileURLWithPath: #"D:\Projects\MyApp\.build\checkouts\Foo\..\Other"#)
        #expect(WindowsPackageCheckouts.isInsideCheckout(insideLowerDrive, checkout: checkout))
        #expect(!WindowsPackageCheckouts.isInsideCheckout(escaped, checkout: checkout))

        #expect(
            WindowsPackageCheckouts.normalizeRepositoryURL("https://git.company.com/org.github.io/Repo.git/\n")
                == "https://git.company.com/org.github.io/repo"
        )
    }
    #endif
}
