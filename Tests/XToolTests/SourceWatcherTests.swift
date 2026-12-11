import Foundation
import Testing
@testable import XToolSupport

struct SourceWatcherTests {
    @Test func seesEditsAndSkipsBuildOutput() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "watch-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let sources = root.appending(path: "Sources/App")
        let output = root.appending(path: "xtool")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let file = sources.appending(path: "ContentView.swift")
        try Data("a".utf8).write(to: file)
        try Data("x".utf8).write(to: output.appending(path: "Built.swift"))

        let watcher = SourceWatcher(root: root, interval: .milliseconds(20))
        let before = watcher.snapshot()
        #expect(before.count == 1)

        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: file.path
        )
        #expect(SourceWatcher.difference(before, watcher.snapshot())?.lastPathComponent == "ContentView.swift")

        try FileManager.default.removeItem(at: file)
        #expect(SourceWatcher.difference(before, watcher.snapshot())?.lastPathComponent == "ContentView.swift")
    }
}
