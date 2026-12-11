import Foundation

/// Notices saved source files by polling modification dates, which works the same everywhere
/// (file system events on Windows miss some editors' save-by-rename).
struct SourceWatcher {
    var root: URL
    var interval: Duration = .milliseconds(400)

    static let extensions: Set<String> = [
        "swift", "h", "m", "c", "cpp", "mm", "plist", "json", "strings", "xcstrings", "yml", "png", "jpg",
    ]
    static let skipped: Set<String> = ["xtool", ".build", ".git", ".swiftpm", "node_modules", "build"]

    /// Waits for a file to change, appear or disappear, and returns it.
    func nextChange() async throws -> URL {
        let before = snapshot()
        while true {
            try await Task.sleep(for: interval)
            let now = snapshot()
            if let changed = Self.difference(before, now) {
                // Let the editor finish writing.
                try await Task.sleep(for: .milliseconds(150))
                return changed
            }
        }
    }

    static func difference(_ old: [URL: Date], _ new: [URL: Date]) -> URL? {
        for (url, date) in new where old[url] != date { return url }
        for url in old.keys where new[url] == nil { return url }
        return nil
    }

    func snapshot() -> [URL: Date] {
        var dates: [URL: Date] = [:]
        walk(root, into: &dates)
        return dates
    }

    /// A plain recursive walk that never enters build output (an enumerator's skipDescendants()
    /// is unreliable in Foundation on Windows, and .build is far too big to poll).
    private func walk(_ directory: URL, into dates: inout [URL: Date]) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys
        ) else { return }
        for url in entries {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true {
                if !Self.skipped.contains(url.lastPathComponent) { walk(url, into: &dates) }
            } else if Self.extensions.contains(url.pathExtension.lowercased()) {
                dates[url] = values?.contentModificationDate
            }
        }
    }
}
