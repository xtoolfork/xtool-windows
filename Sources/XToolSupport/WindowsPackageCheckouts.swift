#if os(Windows)
import Foundation
import Subprocess
import XUtils

/// Makes SwiftPM's git checkouts of package dependencies usable on Windows.
///
/// Two things in otherwise ordinary repositories stop `swift package` here:
/// - Symlinks. Without the privilege to create them git fails ("unable to stat just-written file"), so
///   SwiftPM runs with `core.symlinks=false` and git writes each link as a text file holding its target;
///   a target whose `path:` is such a link then has no sources (RevenueCat's `CustomEntitlementComputation`
///   → `Sources`). Links to directories become junctions (no privilege needed), links to files copies.
/// - Paths Windows can't hold (`docs/…/!=(_:_:).json` in Bodega). git won't check out such a commit
///   at all. Those checkouts are made again here, sparsely without just those paths, and recorded in
///   SwiftPM's workspace state so it keeps them.
struct WindowsPackageCheckouts {
    let packagePath: URL

    private var buildDirectory: URL { packagePath.appending(path: ".build") }
    private var checkoutsDirectory: URL { buildDirectory.appending(path: "checkouts") }
    private var workspaceStateURL: URL { buildDirectory.appending(path: "workspace-state.json") }

    /// git configuration for SwiftPM's checkouts, through `GIT_CONFIG_*` so nothing global changes.
    static func gitEnvironment() -> [Environment.Key: String?] {
        let inherited = ProcessInfo.processInfo.environment
        var index = inherited["GIT_CONFIG_COUNT"].flatMap(Int.init) ?? 0
        var result: [Environment.Key: String?] = [:]
        for (key, value) in [("core.longpaths", "true"), ("core.symlinks", "false")] {
            result[Environment.Key(rawValue: "GIT_CONFIG_KEY_\(index)")!] = key
            result[Environment.Key(rawValue: "GIT_CONFIG_VALUE_\(index)")!] = value
            index += 1
        }
        result["GIT_CONFIG_COUNT"] = String(index)
        return result
    }

    /// Fixes what can be fixed; returns whether anything changed (worth running SwiftPM again).
    @discardableResult
    func repair() async throws -> Bool {
        guard FileManager.default.fileExists(atPath: checkoutsDirectory.path) else { return false }
        var changed = try await recheckoutFailedPins()
        for checkout in (try? FileManager.default.contentsOfDirectory(
            at: checkoutsDirectory, includingPropertiesForKeys: nil
        )) ?? [] where FileManager.default.fileExists(atPath: checkout.appending(path: ".git").path) {
            if try await replaceSymlinkStubs(in: checkout) { changed = true }
        }
        return changed
    }

    // MARK: - Symlinks

    private func replaceSymlinkStubs(in checkout: URL) async throws -> Bool {
        let tree = try await git(["ls-tree", "-r", "-z", "HEAD"], in: checkout)
        var replaced: [String] = []
        for entry in tree.split(separator: "\0") {
            // "<mode> <type> <object>\t<path>"
            guard entry.hasPrefix("120000 "), let tab = entry.firstIndex(of: "\t") else { continue }
            let fields = entry[..<tab].split(separator: " ")
            guard fields.count == 3 else { continue }
            let object = String(fields[2])
            let path = String(entry[entry.index(after: tab)...])
            let link = checkout.appending(path: path)
            // Done already (a junction, a real link, or a copied directory)? A stub is a regular file;
            // a missing entry is a stub an earlier attempt removed.
            if let attributes = try? FileManager.default.attributesOfItem(atPath: Self.fsPath(link)),
               attributes[.type] as? FileAttributeType != .typeRegular {
                continue
            }
            do {
                // The target from git, not from the stub, which may be gone.
                let target = try await git(["cat-file", "blob", object], in: checkout)
                guard !target.isEmpty, !target.contains("\n") else { continue }
                let resolved = link.deletingLastPathComponent().appending(path: target).standardizedFileURL
                var isDirectory: ObjCBool = false
                // Stay inside the checkout: a dependency's link must not reach the rest of the disk.
                guard Self.isInsideCheckout(resolved, checkout: checkout),
                      FileManager.default.fileExists(atPath: Self.fsPath(resolved), isDirectory: &isDirectory)
                else { continue }
                // git can leave the stub read-only, which Windows won't delete.
                try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: Self.fsPath(link))
                try? FileManager.default.removeItem(at: link)
                if isDirectory.boolValue {
                    do {
                        try await makeJunction(at: link, to: resolved)
                    } catch {
                        try? FileManager.default.removeItem(at: link)
                        try FileManager.default.copyItem(at: resolved, to: link)
                    }
                } else {
                    try FileManager.default.copyItem(at: resolved, to: link)
                }
                replaced.append(path)
            } catch {
                // One link that can't be fixed shouldn't stop the build; SwiftPM reports what it needs.
                continue
            }
        }
        guard !replaced.isEmpty else { return false }
        // Keep `git status` clean, so SwiftPM doesn't take the checkout for edited.
        _ = try? await git(["update-index", "--skip-worktree", "--"] + replaced, in: checkout)
        return true
    }

    private func makeJunction(at link: URL, to target: URL) async throws {
        let systemRoot = ProcessInfo.processInfo.environment["SystemRoot"] ?? #"C:\Windows"#
        try await Subprocess.run(
            .path(FilePath("\(systemRoot)\\System32\\cmd.exe")),
            arguments: ["/c", "mklink", "/J", Self.windowsPath(link), Self.windowsPath(target)],
            output: .discarded,
            error: .discarded,
        ).checkSuccess()
    }

    /// `C:/Users/...`: Foundation spells Windows file URLs' paths `/C:/Users/...`, and directory URLs
    /// (as from `contentsOfDirectory`) with a trailing `/`.
    static func fsPath(_ url: URL) -> String {
        var path = url.path(percentEncoded: false)
        if path.hasPrefix("/"), path.dropFirst().dropFirst().first == ":" {
            path.removeFirst()
        }
        while path.count > 3, path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }

    static func isInsideCheckout(_ target: URL, checkout: URL) -> Bool {
        let prefix = (fsPath(checkout.standardizedFileURL) + "/").lowercased()
        return fsPath(target.standardizedFileURL).lowercased().hasPrefix(prefix)
    }

    static func normalizeRepositoryURL(_ url: String) -> String {
        var normalized = url.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: ["/"])
            .lowercased()
        if normalized.hasSuffix(".git") {
            normalized.removeLast(4)
        }
        return normalized.trimmingCharacters(in: ["/"])
    }

    // MARK: - Paths Windows can't hold

    private struct Pin {
        var identity: String
        var location: String
        var revision: String
        var state: [String: Any]
    }

    /// Pins whose commit holds a path Windows can't create: git won't check them out at all, and SwiftPM
    /// may still record a broken checkout in its workspace state. Check them out sparsely, then make sure
    /// the workspace state lists them so SwiftPM keeps the result instead of trying (and failing) again.
    private func recheckoutFailedPins() async throws -> Bool {
        let resolvedURL = packagePath.appending(path: "Package.resolved")
        guard let resolved = try? JSONSerialization.jsonObject(with: Data(contentsOf: resolvedURL)) as? [String: Any],
              let pins = resolved["pins"] as? [[String: Any]],
              var workspace = try? JSONSerialization.jsonObject(with: Data(contentsOf: workspaceStateURL)) as? [String: Any],
              var object = workspace["object"] as? [String: Any],
              var dependencies = object["dependencies"] as? [[String: Any]]
        else { return false }
        let candidates = pins.compactMap { pin -> Pin? in
            guard pin["kind"] as? String == "remoteSourceControl",
                  let identity = pin["identity"] as? String,
                  let location = pin["location"] as? String,
                  let state = pin["state"] as? [String: Any],
                  let revision = state["revision"] as? String else { return nil }
            return Pin(identity: identity, location: location, revision: revision, state: state)
        }

        var changed = false
        for pin in candidates {
            guard let name = try await sparseCheckout(pin) else { continue }
            // Replace any partial entry SwiftPM left, then add ours.
            dependencies.removeAll { ($0["packageRef"] as? [String: Any])?["identity"] as? String == pin.identity }
            dependencies.append([
                "basedOn": NSNull(),
                "packageRef": [
                    "identity": pin.identity,
                    "kind": "remoteSourceControl",
                    "location": pin.location,
                    "name": name,
                ],
                "state": ["checkoutState": pin.state, "name": "sourceControlCheckout"],
                "subpath": name,
            ])
            changed = true
        }
        guard changed else { return false }
        object["dependencies"] = dependencies
        workspace["object"] = object
        let data = try JSONSerialization.data(withJSONObject: workspace, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: workspaceStateURL, options: .atomic)
        return true
    }

    /// Checks `pin` out without the paths Windows can't hold, from SwiftPM's repository cache.
    /// Returns the checkout's directory name, or nil if there's nothing to do this way.
    private func sparseCheckout(_ pin: Pin) async throws -> String? {
        let repositories = buildDirectory.appending(path: "repositories")
        let targetLocation = Self.normalizeRepositoryURL(pin.location)
        var cache: URL?
        for candidate in (try? FileManager.default.contentsOfDirectory(at: repositories, includingPropertiesForKeys: nil)) ?? [] {
            let origin = try? await git(["config", "--get", "remote.origin.url"], in: candidate)
            if let origin, Self.normalizeRepositoryURL(origin) == targetLocation {
                cache = candidate
                break
            }
        }
        guard let cache else { return nil }
        let invalid = try await git(["ls-tree", "-r", "-z", "--name-only", pin.revision], in: cache)
            .split(separator: "\0").map(String.init).filter(Self.isInvalidOnWindows)
        // Only for this kind of failure: anything else is SwiftPM's to report.
        guard !invalid.isEmpty else { return nil }

        // SwiftPM names a checkout after its repository cache, minus the hash suffix.
        let cacheName = cache.lastPathComponent
        let name = cacheName.lastIndex(of: "-").map { String(cacheName[..<$0]) } ?? cacheName
        let checkout = checkoutsDirectory.appending(path: name)
        // Already ours from an earlier build: sparse, at the pinned revision. Keep it (no re-clone).
        if FileManager.default.fileExists(atPath: checkout.appending(path: ".git").path),
           (try? await git(["config", "--get", "core.sparseCheckout"], in: checkout))?
               .trimmingCharacters(in: .whitespacesAndNewlines) == "true",
           (try? await git(["rev-parse", "HEAD"], in: checkout))?
               .trimmingCharacters(in: .whitespacesAndNewlines) == pin.revision {
            return name
        }
        try? FileManager.default.removeItem(at: checkout)
        _ = try await git(["clone", "--quiet", "--no-checkout", Self.fsPath(cache), Self.fsPath(checkout)], in: checkoutsDirectory)
        _ = try await git(["config", "core.sparseCheckout", "true"], in: checkout)
        _ = try await git(["config", "core.sparseCheckoutCone", "false"], in: checkout)
        // The excluded paths are never written, so git's guard against them can stand down for the index.
        _ = try await git(["config", "core.protectNTFS", "false"], in: checkout)
        let patterns = ["/*"] + invalid.map { "!/" + Self.escapeGlob($0) }
        try (patterns.joined(separator: "\n") + "\n").write(
            to: checkout.appending(path: ".git/info/sparse-checkout"), atomically: true, encoding: .utf8
        )
        _ = try await git(["checkout", "--quiet", "--force", pin.revision], in: checkout)
        return name
    }

    /// Whether some component of `path` can't be a Windows file name, or is one git's NTFS protection
    /// guards (`.git` spelled another way).
    static func isInvalidOnWindows(_ path: String) -> Bool {
        let reserved = Set(["CON", "PRN", "AUX", "NUL"] + (1...9).flatMap { ["COM\($0)", "LPT\($0)"] })
        return path.split(separator: "/").contains { component in
            if component.contains(where: { "<>:\"|?*\\".contains($0) || $0.asciiValue.map { $0 < 32 } == true }) {
                return true
            }
            if component.hasSuffix(".") || component.hasSuffix(" ") { return true }
            let stem = component.split(separator: ".", maxSplits: 1).first.map(String.init) ?? ""
            if reserved.contains(stem.uppercased()) { return true }
            let lowered = component.lowercased()
            return lowered == ".git" || (lowered.hasPrefix("git~") && lowered.dropFirst(4).allSatisfy(\.isNumber))
        }
    }

    private static func windowsPath(_ url: URL) -> String {
        fsPath(url).replacing("/", with: "\\")
    }

    private static func escapeGlob(_ path: String) -> String {
        var result = ""
        for character in path {
            if "*?[]\\!#".contains(character) { result.append("\\") }
            result.append(character)
        }
        return result
    }

    private func git(_ arguments: [String], in directory: URL) async throws -> String {
        var arguments = arguments
        // `-c` first: the cache's own paths are long too.
        arguments.insert(contentsOf: ["-c", "core.longpaths=true", "-c", "core.symlinks=false"], at: 0)
        let result = try await Subprocess.run(
            .name("git"),
            arguments: Arguments(arguments),
            workingDirectory: FilePath(Self.fsPath(directory)),
            output: .string(limit: .max),
            error: .discarded,
        ).checkSuccess()
        return result.standardOutput ?? ""
    }
}
#endif
