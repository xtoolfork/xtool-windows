import Foundation
import Testing
import XKit
@testable import XToolSupport

struct DeviceLogsTests {
    @Test func parsesALogLine() {
        let line = DeviceLog.Line("Dec 11 12:34:56 iPhone MyApp(Foundation)[812] <Error>: boom")
        #expect(line.process == "MyApp")
        #expect(line.pid == 812)
        #expect(line.level == "Error")
    }

    @Test func parsesAProcessWithoutLibrary() {
        let line = DeviceLog.Line("Dec  1 01:02:03 iPhone backboardd[64] <Notice>: hi")
        #expect(line.process == "backboardd")
        #expect(line.pid == 64)
        #expect(line.level == "Notice")
    }

    @Test func leavesOddLinesAlone() {
        let line = DeviceLog.Line("--- last message repeated 2 times ---")
        #expect(line.process == nil)
        #expect(line.level == nil)
    }

    @Test func decodesVisEscapedUTF8() {
        // "Привет" is D0 9F D1 80 D0 B8 D0 B2 D0 B5 D1 82.
        let escaped = #"\M-P\M^_\M-Q\M^@\M-P\M-8\M-P\M-2\M-P\M-5\M-Q\M^B and \\ \^I"#
        #expect(DeviceLog.decodeVis(Array(escaped.utf8)) == "Привет and \\ \t")
    }

    static let ips = """
    {"app_name":"Demo","bundleID":"com.example.demo","app_version":"1.0","os_version":"iPhone OS 27.2.1 (24B156)","bug_type":"309","timestamp":"2026-12-11 10:00:00.00 +0300"}
    {"exception":{"type":"EXC_BREAKPOINT","signal":"SIGTRAP"},"faultingThread":1,
     "asi":{"libswiftCore.dylib":["Demo/ContentView.swift:12: Fatal error: oops"]},
     "threads":[{"frames":[{"imageOffset":16,"imageIndex":1,"symbol":"mach_msg2_trap","symbolLocation":8}]},
                {"triggered":true,"queue":"com.apple.main-thread","frames":[
                  {"imageOffset":4096,"imageIndex":0},
                  {"imageOffset":32,"imageIndex":1,"symbol":"start","symbolLocation":4}]}],
     "usedImages":[{"name":"Demo","path":"/private/var/containers/Bundle/Application/X/Demo.app/Demo","uuid":"00000000-0000-0000-0000-000000000001","base":4294967296},
                   {"name":"libsystem_kernel.dylib","path":"/usr/lib/system/libsystem_kernel.dylib","base":6442450944}]}
    """

    @Test func readsAnIPSReport() throws {
        let report = try CrashReport(Data(Self.ips.utf8))
        #expect(report.osVersion?.version == "27.2.1")
        #expect(report.osVersion?.build == "24B156")
        #expect(report.body?.faultingThread == 1)
        #expect(CrashSymbolicator.isAppImage(report.body!.usedImages![0]))
        #expect(!CrashSymbolicator.isAppImage(report.body!.usedImages![1]))
    }

    @Test func rendersTheCrashedThread() throws {
        let report = try CrashReport(Data(Self.ips.utf8))
        let text = report.render(allThreads: false, resolved: [0: [4096: ("ContentView.body.getter", "ContentView.swift:12")]])
        #expect(text.contains("Demo 1.0 (com.example.demo)"))
        #expect(text.contains("EXC_BREAKPOINT (SIGTRAP)"))
        #expect(text.contains("Fatal error: oops"))
        #expect(text.contains("Thread 1 crashed (com.apple.main-thread):"))
        #expect(text.contains("ContentView.body.getter  (ContentView.swift:12)"))
        #expect(text.contains("start + 4"))
        #expect(!text.contains("mach_msg2_trap"))
    }

    @Test func readsMachOTextAddressAndUUID() {
        var header = Data(count: 32)
        func put32(_ value: UInt32, at offset: Int, in data: inout Data) {
            for i in 0..<4 { data[offset + i] = UInt8((value >> (8 * UInt32(i))) & 0xFF) }
        }
        put32(0xFEED_FACF, at: 0, in: &header)
        put32(2, at: 16, in: &header)
        put32(72 + 24, at: 20, in: &header)
        var segment = Data(count: 72)
        put32(0x19, at: 0, in: &segment)
        put32(72, at: 4, in: &segment)
        segment.replaceSubrange(8..<14, with: Array("__TEXT".utf8))
        put32(0x8000_0000, at: 24, in: &segment)
        put32(0x1, at: 28, in: &segment)
        var uuid = Data(count: 24)
        put32(0x1B, at: 0, in: &uuid)
        put32(24, at: 4, in: &uuid)
        for i in 0..<16 { uuid[8 + i] = UInt8(i) }
        let info = MachOInfo(data: header + segment + uuid, readAt: { _, _ in Data() })
        #expect(info?.textVMAddress == 0x1_8000_0000)
        #expect(info?.uuid == "00010203-0405-0607-0809-0A0B0C0D0E0F")
    }

    @Test func formatsSymbolizerLocationsWithWindowsDriveLetters() {
        #expect(CrashSymbolicator.formatSymbolizerLocation("path/File.swift:12:5") == "File.swift:12")
        #expect(CrashSymbolicator.formatSymbolizerLocation(#"C:\Users\expo\App\ContentView.swift:42:9"#) == "ContentView.swift:42")
        #expect(CrashSymbolicator.formatSymbolizerLocation(#"C:\Users\expo\App\ContentView.swift:42"#) == "ContentView.swift:42")
        #expect(CrashSymbolicator.formatSymbolizerLocation("D:/Work/MyApp/Main.swift:7:0") == "Main.swift:7")
        #expect(CrashSymbolicator.formatSymbolizerLocation(#"C:\Users\expo\App\ContentView.swift:0:0"#) == nil)
        #expect(CrashSymbolicator.formatSymbolizerLocation("??:0:0") == nil)
    }

    @Test func ignoresTruncatedMachOLoadCommands() {
        var header = Data(count: 32)
        func put32(_ value: UInt32, at offset: Int, in data: inout Data) {
            for i in 0..<4 { data[offset + i] = UInt8((value >> (8 * UInt32(i))) & 0xFF) }
        }
        put32(0xFEED_FACF, at: 0, in: &header)
        put32(1, at: 16, in: &header)
        put32(16, at: 20, in: &header)
        // Declare LC_SEGMENT_64 (0x19) with a bogus 16-byte size instead of 72.
        var truncatedSegment = Data(count: 16)
        put32(0x19, at: 0, in: &truncatedSegment)
        put32(16, at: 4, in: &truncatedSegment)
        #expect(MachOInfo(data: header + truncatedSegment, readAt: { _, _ in Data() }) == nil)
    }
}
