import Foundation
import XKit
import Dependencies
import Subprocess
import XUtils

extension ZIPCompressor: DependencyKey {
    public static let liveValue = ZIPCompressor(
        compress: { dir, progress in
            progress(nil)

            let dest = dir.deletingLastPathComponent().appendingPathComponent("app.ipa")

            #if os(Windows)
            // Neither zip nor unzip ships with Windows, but libarchive's bsdtar does
            // and writes zip: stored like `-0`, links kept like `-y`.
            let (executable, arguments): (Executable, [String]) = (windowsTar, [
                "-c", "-f", dest.path, "--format", "zip", "--options", "zip:compression=store",
                dir.lastPathComponent,
            ])
            #else
            let (executable, arguments): (Executable, [String]) = (
                .name("zip"), ["-yqru0", dest.path, dir.lastPathComponent]
            )
            #endif
            try await Subprocess.run(
                executable,
                arguments: Arguments(arguments),
                workingDirectory: FilePath(dir.deletingLastPathComponent()),
                output: .discarded,
            ).checkSuccess()

            return dest
        },
        decompress: { ipa, directory, progress in
            progress(nil)

            #if os(Windows)
            // unzip -d creates the destination; tar -C needs it to exist.
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let (executable, arguments): (Executable, [String]) = (
                windowsTar, ["-x", "-f", ipa.path, "-C", directory.path]
            )
            #else
            let (executable, arguments): (Executable, [String]) = (
                .name("unzip"), ["-q", ipa.path, "-d", directory.path]
            )
            #endif
            try await Subprocess.run(
                executable,
                arguments: Arguments(arguments),
                output: .discarded,
            ).checkSuccess()
        }
    )
}

#if os(Windows)
/// The system's tar.exe (bsdtar): Git's GNU tar, often earlier on PATH, reads `C:` as a host.
private var windowsTar: Executable {
    let systemRoot = ProcessInfo.processInfo.environment.first {
        $0.key.uppercased() == "SYSTEMROOT"
    }?.value ?? #"C:\Windows"#
    return .path(FilePath(systemRoot).appending("System32").appending("tar.exe"))
}
#endif
