import ArgumentParser
import Dependencies
import Foundation
import Subprocess
import XCLIUtils
import XUtils
#if os(Windows)
import WinSDK
#endif

struct DoctorCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "doctor",
        abstract: "Check that everything xtool needs is installed",
        discussion: """
        Checks the Swift toolchain, the Darwin SDK and the Apple sign-in; on Windows also the MSVC \
        build tools, a POSIX shell, Developer Mode, long paths, Apple's device service and xtool's own \
        files. Prints how to fix what is missing; exits with an error if something required is.
        """
    )

    func run() async throws {
        var checks: [Check] = []
        checks.append(await Self.swiftToolchain())
        #if os(Windows)
        checks += Self.windowsChecks()
        checks.append(await Self.appleDeviceService())
        #endif
        checks.append(Self.darwinSDK())
        checks.append(Self.signIn())
        #if os(Windows)
        checks += Self.optionalTools()
        #endif

        for check in checks {
            d.out.print("\(check.status.symbol) \(check.name): \(check.detail)")
            if check.status != .ok, let fix = check.fix {
                d.out.print("    fix: \(fix)")
            }
        }
        let failed = checks.filter { $0.status == .missing }.count
        d.out.print()
        if failed > 0 {
            d.out.print("\(failed) required item(s) missing.")
            throw ExitCode.failure
        }
        d.out.print("Ready.")
    }

    struct Check {
        enum Status {
            case ok
            /// works, but something is degraded or optional
            case warning
            /// required and missing: builds or installs will fail
            case missing

            var symbol: String {
                switch self {
                case .ok: "[ok]  "
                case .warning: "[warn]"
                case .missing: "[fail]"
                }
            }
        }

        var name: String
        var status: Status
        var detail: String
        var fix: String?
    }

    private static func swiftToolchain() async -> Check {
        do {
            let toolchain = try await ToolchainProvider.liveValue.toolchain()
            return Check(
                name: "Swift toolchain", status: .ok,
                detail: "\(toolchain.swiftVersion) at \(toolchain.swiftTool.string)"
            )
        } catch {
            #if os(Windows)
            let fix = "winget install --id Swift.Toolchain -e"
            #else
            let fix = "install Swift from https://swift.org/install"
            #endif
            return Check(name: "Swift toolchain", status: .missing, detail: "\(error)", fix: fix)
        }
    }

    private static func darwinSDK() -> Check {
        guard let sdk = try? DarwinSDK.current() else {
            return Check(
                name: "Darwin SDK", status: .missing, detail: "not installed",
                fix: "download Xcode.xip from https://developer.apple.com/download/all/, then `xtool setup`"
            )
        }
        #if os(Windows)
        let toolset = sdk.bundle.appendingPathComponent("toolset/bin")
        let missing = ["actool", "ibtool", "momc", "mapc", "xcstringstool", "ld64.lld"].filter {
            !FileManager.default.fileExists(atPath: toolset.appendingPathComponent("\($0).exe").path)
        }
        if !missing.isEmpty {
            return Check(
                name: "Darwin SDK", status: .warning,
                detail: "\(sdk.version) without \(missing.joined(separator: ", ")) in its toolset",
                fix: "reinstall it with this xtool: `xtool sdk install <Xcode.xip>`"
            )
        }
        #endif
        return Check(name: "Darwin SDK", status: .ok, detail: "\(sdk.version) (\(sdk.flavor)) at \(sdk.bundle.path)")
    }

    private static func signIn() -> Check {
        if (try? AuthToken.savedIfPresent()) != nil {
            return Check(name: "Apple sign-in", status: .ok, detail: "signed in")
        }
        return Check(
            name: "Apple sign-in", status: .warning,
            detail: "not signed in (needed to sign and install on a device)", fix: "xtool auth"
        )
    }

    #if os(Windows)
    private static func windowsChecks() -> [Check] {
        var checks: [Check] = []
        let environment = ProcessInfo.processInfo.environment

        // xtool's own files, next to xtool.exe
        let bin = Bundle.main.executableURL?.deletingLastPathComponent()
        let emulator = bin?.appendingPathComponent("xtool-emulate-tool.exe")
        if let emulator, FileManager.default.fileExists(atPath: emulator.path) {
            checks.append(Check(name: "xtool files", status: .ok, detail: bin?.path ?? ""))
        } else {
            checks.append(Check(
                name: "xtool files", status: .missing,
                detail: "xtool-emulate-tool.exe is not next to xtool.exe",
                fix: "reinstall xtool (the whole bin folder of the release)"
            ))
        }
        if let bin, !FileManager.default.fileExists(atPath: bin.appendingPathComponent("swift_idevice.dll").path) {
            checks.append(Check(
                name: "iOS 17+ services", status: .warning,
                detail: "swift_idevice.dll is not next to xtool.exe (debugging and tests on iOS 17+)",
                fix: "reinstall xtool (the whole bin folder of the release)"
            ))
        }

        // MSVC: Swift on Windows links host code (package manifests, plugins, macros) with it
        let vswhere = (environment["ProgramFiles(x86)"] ?? #"C:\Program Files (x86)"#)
            + #"\Microsoft Visual Studio\Installer\vswhere.exe"#
        let hasMSVC = FileManager.default.fileExists(atPath: vswhere) && runQuiet(vswhere, [
            "-latest", "-products", "*",
            "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
            "-property", "installationPath",
        ]).map { !$0.isEmpty } == true
        checks.append(hasMSVC
            ? Check(name: "MSVC build tools", status: .ok, detail: "found")
            : Check(
                name: "MSVC build tools", status: .missing,
                detail: "no Visual Studio with the C++ x64 tools",
                fix: #"winget install --id Microsoft.VisualStudio.2022.BuildTools -e --override "--passive --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended""#
            ))

        // script phases run with sh.exe (swift-build's windowsShellPath: PATH, then Git's usr\bin)
        let path = (environment["Path"] ?? environment["PATH"] ?? "").split(separator: ";").map(String.init)
        let gitBin = (environment["ProgramFiles"] ?? #"C:\Program Files"#) + #"\Git\usr\bin"#
        let shell = (path + [gitBin]).map { $0 + #"\sh.exe"# }.first { FileManager.default.fileExists(atPath: $0) }
        checks.append(shell.map { Check(name: "POSIX shell", status: .ok, detail: $0) } ?? Check(
            name: "POSIX shell", status: .missing,
            detail: "no sh.exe for build script phases", fix: "winget install --id Git.Git -e"
        ))

        let appModelUnlock = #"SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock"#
        checks.append(registryDWORD(appModelUnlock, "AllowDevelopmentWithoutDevLicense") == 1
            ? Check(name: "Developer Mode", status: .ok, detail: "on")
            : Check(
                name: "Developer Mode", status: .missing,
                detail: "off: the SDK and CocoaPods need symbolic links",
                fix: "Settings > System > For developers > Developer Mode"
            ))

        checks.append(registryDWORD(#"SYSTEM\CurrentControlSet\Control\FileSystem"#, "LongPathsEnabled") == 1
            ? Check(name: "Long paths", status: .ok, detail: "on")
            : Check(
                name: "Long paths", status: .warning,
                detail: "off: deep project paths (React Native, Xcode) may fail",
                fix: #"(admin) reg add HKLM\SYSTEM\CurrentControlSet\Control\FileSystem /v LongPathsEnabled /t REG_DWORD /d 1 /f"#
            ))
        return checks
    }

    /// Apple Mobile Device Service (usbmuxd): every connection to a device goes through it.
    private static func appleDeviceService() async -> Check {
        let output = runQuiet(#"C:\Windows\System32\sc.exe"#, ["query", "Apple Mobile Device Service"]) ?? ""
        if output.contains("RUNNING") {
            return Check(name: "Apple device service", status: .ok, detail: "running")
        }
        return Check(
            name: "Apple device service", status: .missing,
            detail: output.contains("STOPPED") ? "installed but stopped" : "not installed (USB access to the iPhone)",
            fix: output.contains("STOPPED")
                ? #"(admin) sc start "Apple Mobile Device Service""#
                : "install Apple Devices: winget install --id 9NP83LWLPZ9K -s msstore"
        )
    }

    private static func optionalTools() -> [Check] {
        let environment = ProcessInfo.processInfo.environment
        var checks: [Check] = []
        if runQuiet(#"C:\Windows\System32\where.exe"#, ["pod"]) != nil {
            let shim = environment["RUBYOPT"]?.contains("xtool_cocoapods_windows") == true
            checks.append(Check(
                name: "CocoaPods (optional)", status: shim ? .ok : .warning,
                detail: shim ? "with xtool's Windows shim" : "installed, but RUBYOPT doesn't load xtool's shim",
                fix: "set RUBYOPT=-r<xtool>/share/cocoapods/xtool_cocoapods_windows.rb"
            ))
        }
        if runQuiet(#"C:\Windows\System32\where.exe"#, ["node"]) != nil {
            checks.append(Check(name: "Node.js (optional)", status: .ok, detail: "found (React Native)"))
        }
        return checks
    }

    private static func registryDWORD(_ key: String, _ value: String) -> DWORD? {
        var data: DWORD = 0
        var size = DWORD(MemoryLayout<DWORD>.size)
        let status = key.withCString(encodedAs: UTF16.self) { key in
            value.withCString(encodedAs: UTF16.self) { value in
                RegGetValueW(HKEY_LOCAL_MACHINE, key, value, DWORD(RRF_RT_REG_DWORD), nil, &data, &size)
            }
        }
        return status == ERROR_SUCCESS ? data : nil
    }

    /// Runs a tool and returns its trimmed stdout if it succeeded.
    private static func runQuiet(_ executable: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    #endif
}
