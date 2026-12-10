import Foundation

#if os(Windows)
/// The local-copy subset of rsync that CocoaPods' script phases use (Windows has no rsync):
/// `rsync --delete -av --filter "P .*.??????" --links --filter "- CVS/" … SOURCE DEST`,
/// `rsync -auv SOURCE DEST`, and
/// `rsync -avr --copy-links --no-relative --exclude '*/.svn/*' --files-from=LIST / DEST`.
/// Symbolic links are copied as the files they point to.
struct RsyncTool: EmulatedTool {
    var name: String { "rsync" }

    func execute(
        commandLine: [String],
        workingDirectory: String?,
        environment: [String: String]
    ) async throws -> EmulatedToolResult {
        do {
            let output = try Rsync(arguments: Array(commandLine.dropFirst()), workingDirectory: workingDirectory).run()
            return .result(status: .exit(0), stdout: Data(output.utf8), stderr: Data())
        } catch {
            return .result(status: .exit(1), stdout: Data(), stderr: Data("rsync: \(error)\n".utf8))
        }
    }
}

private struct Rsync {
    struct Failure: Error, CustomStringConvertible {
        var description: String
    }

    var delete = false
    var update = false
    var verbose = false
    var relative = true
    var excludes: [String] = []
    var filesFrom: String?
    var paths: [String] = []
    let base: URL
    private let fileManager = FileManager.default

    init(arguments: [String], workingDirectory: String?) throws {
        base = URL(fileURLWithPath: workingDirectory ?? FileManager.default.currentDirectoryPath, isDirectory: true)
        var iterator = arguments.makeIterator()
        func value(_ option: String) throws -> String {
            guard let value = iterator.next() else { throw Failure(description: "\(option) needs a value") }
            return value
        }
        while let argument = iterator.next() {
            switch argument {
            case "--delete": delete = true
            case "--links", "--copy-links", "--recursive", "--archive", "--times", "--perms": break
            case "--no-relative": relative = false
            case "--update": update = true
            case "--verbose": verbose = true
            case "--filter": try addFilter(value(argument))
            case "--exclude": excludes.append(try value(argument))
            case _ where argument.hasPrefix("--filter="): try addFilter(String(argument.dropFirst(9)))
            case _ where argument.hasPrefix("--exclude="): excludes.append(String(argument.dropFirst(10)))
            case _ where argument.hasPrefix("--files-from="): filesFrom = String(argument.dropFirst(13))
            case "--files-from": filesFrom = try value(argument)
            case _ where argument.hasPrefix("--"):
                throw Failure(description: "unsupported option \(argument)")
            case _ where argument.hasPrefix("-") && argument.count > 1:
                for flag in argument.dropFirst() {
                    switch flag {
                    case "a", "r", "l", "L", "p", "t", "g", "o", "D": break
                    case "v": verbose = true
                    case "u": update = true
                    case "R": relative = true
                    default: throw Failure(description: "unsupported option -\(flag)")
                    }
                }
            default:
                paths.append(argument)
            }
        }
        guard paths.count >= 2 else { throw Failure(description: "expected a source and a destination") }
    }

    private mutating func addFilter(_ rule: String) throws {
        if rule.hasPrefix("- ") {
            excludes.append(String(rule.dropFirst(2)))
        } else if rule.hasPrefix("P ") {
            // protect from deletion: we only delete what isn't in the source anyway
        } else {
            throw Failure(description: "unsupported filter rule '\(rule)'")
        }
    }

    func run() throws -> String {
        var log: [String] = []
        let destination = url(paths.last!)
        let sources = paths.dropLast()

        if let filesFrom {
            // Each listed path is relative to the (single) source directory.
            guard sources.count == 1 else { throw Failure(description: "--files-from takes one source") }
            let root = url(sources.first!)
            let list = try String(contentsOf: url(filesFrom), encoding: .utf8)
            try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
            for line in list.split(whereSeparator: \.isNewline) {
                let entry = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\", with: "/")
                guard !entry.isEmpty else { continue }
                let source = Self.isAbsolute(entry) ? URL(fileURLWithPath: entry) : root.appending(path: entry)
                guard !isExcluded(relativePath: entry, isDirectory: isDirectory(source)) else { continue }
                let relativePath = relative ? entry : source.lastPathComponent
                let target = destination.appending(path: relativePath)
                try fileManager.createDirectory(
                    at: target.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try copy(source, to: target, relativePath: relativePath, log: &log)
            }
            return output(log)
        }

        let destinationIsDirectory = paths.last!.hasSuffix("/") || sources.count > 1 || isDirectory(destination)
        for path in sources {
            let source = url(path)
            guard fileManager.fileExists(atPath: source.path) else {
                throw Failure(description: "link_stat \"\(source.path)\" failed: No such file or directory")
            }
            if path.hasSuffix("/") {
                // trailing slash: the directory's contents
                try copyDirectoryContents(source, to: destination, relativePath: "", log: &log)
            } else if destinationIsDirectory {
                try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
                let name = source.lastPathComponent
                guard !isExcluded(relativePath: name, isDirectory: isDirectory(source)) else { continue }
                try copy(source, to: destination.appending(path: name), relativePath: name, log: &log)
            } else {
                try fileManager.createDirectory(
                    at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try copy(source, to: destination, relativePath: source.lastPathComponent, log: &log)
            }
        }
        return output(log)
    }

    private func output(_ log: [String]) -> String {
        verbose ? (["sending incremental file list"] + log + [""]).joined(separator: "\n") : ""
    }

    private func copy(_ source: URL, to target: URL, relativePath: String, log: inout [String]) throws {
        if isDirectory(source) {
            try copyDirectoryContents(source, to: target, relativePath: relativePath, log: &log)
            return
        }
        if isDirectory(target) { try fileManager.removeItem(at: target) }
        if update, let targetDate = modificationDate(target), let sourceDate = modificationDate(source),
           targetDate > sourceDate {
            return
        }
        if fileManager.fileExists(atPath: target.path) { try fileManager.removeItem(at: target) }
        try fileManager.copyItem(at: source.resolvingSymlinksInPath(), to: target)
        log.append(relativePath)
    }

    private func copyDirectoryContents(_ source: URL, to target: URL, relativePath: String, log: inout [String]) throws {
        if fileManager.fileExists(atPath: target.path), !isDirectory(target) { try fileManager.removeItem(at: target) }
        try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
        if !relativePath.isEmpty { log.append(relativePath + "/") }
        var kept: Set<String> = []
        for name in try fileManager.contentsOfDirectory(atPath: source.path).sorted() {
            let child = source.appending(path: name)
            let childPath = relativePath.isEmpty ? name : "\(relativePath)/\(name)"
            guard !isExcluded(relativePath: childPath, isDirectory: isDirectory(child)) else { continue }
            kept.insert(name)
            try copy(child, to: target.appending(path: name), relativePath: childPath, log: &log)
        }
        guard delete else { return }
        for name in try fileManager.contentsOfDirectory(atPath: target.path) where !kept.contains(name) {
            let childPath = relativePath.isEmpty ? name : "\(relativePath)/\(name)"
            // excluded files on the receiving side are left alone, as rsync does without --delete-excluded
            guard !isExcluded(relativePath: childPath, isDirectory: isDirectory(target.appending(path: name))) else {
                continue
            }
            try fileManager.removeItem(at: target.appending(path: name))
            log.append("deleting \(childPath)")
        }
    }

    /// rsync's exclude patterns: a trailing `/` matches only directories; a pattern with another `/`
    /// matches the end of the path, one without matches the name; `*`, `?` and `[...]` as in globs.
    /// `/x`, `\x` and UNC paths (after `\` → `/`), and drive paths `C:...`.
    private static func isAbsolute(_ path: String) -> Bool {
        path.hasPrefix("/") || path.dropFirst().hasPrefix(":")
    }

    private func isExcluded(relativePath: String, isDirectory: Bool) -> Bool {
        let path = relativePath.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/").joined(separator: "/")
        let name = path.split(separator: "/").last.map(String.init) ?? path
        return excludes.contains { rawPattern in
            var pattern = rawPattern
            if pattern.hasSuffix("/") {
                guard isDirectory else { return false }
                pattern.removeLast()
            }
            if pattern.hasPrefix("/") {
                return Self.glob(String(pattern.dropFirst()), matches: path)
            }
            if pattern.contains("/") {
                // match the pattern against every trailing run of path components
                let components = path.split(separator: "/")
                return components.indices.contains { start in
                    Self.glob(pattern, matches: components[start...].joined(separator: "/"))
                } || Self.glob(pattern, matches: "/" + path)
            }
            return Self.glob(pattern, matches: name)
        }
    }

    static func glob(_ pattern: String, matches string: String) -> Bool {
        let p = Array(pattern), s = Array(string)
        func match(_ i: Int, _ j: Int) -> Bool {
            if i == p.count { return j == s.count }
            switch p[i] {
            case "*":
                // `*` doesn't cross `/`; `**` does
                let crosses = i + 1 < p.count && p[i + 1] == "*"
                let next = crosses ? i + 2 : i + 1
                var k = j
                while true {
                    if match(next, k) { return true }
                    if k == s.count || (!crosses && s[k] == "/") { return false }
                    k += 1
                }
            case "?":
                return j < s.count && s[j] != "/" && match(i + 1, j + 1)
            case "[":
                guard j < s.count, let close = p[(i + 1)...].firstIndex(of: "]") else { return false }
                var set = p[(i + 1)..<close]
                let negated = set.first == "!" || set.first == "^"
                if negated { set = set.dropFirst() }
                return set.contains(s[j]) != negated && match(close + 1, j + 1)
            default:
                return j < s.count && p[i] == s[j] && match(i + 1, j + 1)
            }
        }
        return match(0, 0)
    }

    private func url(_ path: String) -> URL {
        URL(fileURLWithPath: path, relativeTo: base).standardizedFileURL
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func modificationDate(_ url: URL) -> Date? {
        (try? fileManager.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}
#endif
