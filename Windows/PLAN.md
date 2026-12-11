# xtool on Windows — plan to production

Order: functionality first, then hardening, then release. ✅ done · 🔄 in progress · ⏳ next · 🔒 needs the user.

## 1. Functionality

| # | Item | State | Done when |
|---|------|-------|-----------|
| 1.1 | CocoaPods | ✅ | Alamofire project builds and embeds the framework |
| 1.2 | React Native | ✅ | `pod install` (86 pods) and `xtool dev build` of react-native-gallery: `.app` with React, Hermes and the Hermes-bytecode JS bundle |
| 1.3 | React Native on the device | 🔒 | the app starts on the iPhone (Metro bundle or embedded bundle) |
| 1.4 | XCTest on the device | 🔒 | `xtool dev test` runs DemoKitTests on the iPhone: 2 pass, 1 expected failure |
| 1.5 | TestFlight upload | 🔒 | `xtool dev upload` processed by App Store Connect (needs a paid team and an API key) |
| 1.6 | F5 debugging in VS Code | 🔒 | built: `xtool dev run --launch/--debug`, `xtool dev vscode` writes tasks.json + launch.json (lldb-dap attach); check F5 on the iPhone |
| 1.7 | Hot reload on the device (SwiftUI previews substitute) | ⏳ | edit a SwiftUI view, see it on the phone without a reinstall |
| 1.8 | UI tests (XCUITest) | ⏳ | after 1.4; the runner needs a target app |
| 1.9 | Flutter | 🔄 | debug builds; release/profile wired through `XTOOL_GEN_SNAPSHOT` (prebuilt cross-host `gen_snapshot`), not yet run on the device |

## 2. Hardening

| # | Item | State |
|---|------|-------|
| 2.1 | Code review findings (opencode) | ✅ fixed or answered in `opencode_for_claude/claude-responses.md` |
| 2.2 | Unit tests compile and pass on Windows (debug build) | ✅ 152 tests in 24 suites pass (`validateXcode` cancels without an Xcode.app, as on Linux) |
| 2.3 | Ctrl+C behaviour checked at runtime | ✅ the build's process tree stops; xtool prints "Cancelled." |
| 2.4 | Resource compilers (actool, ibtool, momc, ...) installed into the SDK by `xtool sdk install` instead of copied by hand | ⏳ |
| 2.5 | One setup script: Swift, vcpkg libs, Ruby + CocoaPods + MSYS2 curl, SDK | ⏳ |
| 2.6 | `xtool.exe` exits 0xC0000135 without the Swift runtime on PATH: ship the runtime DLLs next to it | ⏳ |

## 3. Release

| # | Item | State |
|---|------|-------|
| 3.1 | Commits per area (port, dev test, dev upload, CocoaPods/RN), `Package.resolved` left out | ✅ 3e42324..5a76d47 (local, not pushed) |
| 3.2 | Own repo `xtool-windows`, private first; 14 dependency forks with `windows` branches; Package.swift on the forks; real `Package.resolved` | 🔒 the user's "yes", `gh auth login` by the user |
| 3.3 | Windows CI (`windows-latest`: build + tests) | ⏳ after 3.2 |
| 3.4 | README for Windows: install, first app, CocoaPods/RN, limits (no simulator) | ⏳ |
| 3.5 | Packaged release: zip/installer with `xtool.exe`, runtime DLLs, `xtool-emulate-tool.exe`, `swift_idevice.dll`, CocoaPods shim | ⏳ |
| 3.6 | Public | 🔒 |

## 4. Universal installer

Goal: a clean Windows 10/11 machine to "app on the iPhone" with one command and no building from source.
`irm <url>/install.ps1 | iex` (or `xtool-setup.exe`, the same script) opens a console, says what it
will install and change, asks once, then installs with progress; re-running it repairs or updates.

What a user's machine needs (the build machine also needs Rust, vcpkg, the patches; users don't):

| Piece | Why | How |
|---|---|---|
| Swift 6.4.3 toolchain | swiftc/clang compile the app; Package.swift manifests | `winget install Swift.Toolchain` (pinned version) |
| VS Build Tools (MSVC + Windows SDK) | Swift on Windows links host code (manifests, plugins) with them | winget, `--override` with the two workloads |
| Git for Windows | `sh` for script phases, git for packages | `winget install Git.Git` |
| Apple Devices app (or iTunes) | Apple Mobile Device Service: USB to the iPhone (usbmuxd) | winget msstore `9NP83LWLPZ9K` |
| Developer Mode | symlinks (SDK extraction, CocoaPods headers) | registry `AllowDevelopmentWithoutDevLicense`, admin |
| Long paths | Xcode/RN paths past 260 chars | registry `LongPathsEnabled`, admin |
| xtool bundle | the tool | release zip into `%LOCALAPPDATA%\xtool`, on the user PATH |
| Darwin SDK | iOS headers, frameworks, toolset | `xtool setup`: Apple ID, Xcode.xip the user downloads (Apple's terms), `xtool sdk install` |
| optional: Ruby 3.4 + CocoaPods + MSYS2 curl | CocoaPods projects | `-CocoaPods`: winget RubyInstaller, `gem install cocoapods`, `pacman -S curl`, `RUBYOPT` set for the user |
| optional: Node LTS | React Native / Expo | `-ReactNative`: winget `OpenJS.NodeJS.LTS` |

The xtool bundle (zip):
`bin/xtool.exe`, `xtool-emulate-tool.exe`, `swift_idevice.dll`, the Swift runtime DLLs it was built with
(so a different installed toolchain can't break it: 0xC0000135), the vcpkg DLLs (libimobiledevice,
libplist, openssl, lzma, zlib), the resource compilers (actool, ibtool, momc), `share/cocoapods/` (shim, bin).

| # | Item | State |
|---|------|-------|
| 4.1 | `Windows/package.sh`: collect the bundle (DLL closure via `llvm-readobj --coff-imports`), zip, sha256 | ✅ 172 MB zip (422 MB unpacked; xtool.exe 283 MB) |
| 4.2 | Bundle self-contained: xtool.exe runs from a folder without env.sh (runtime + vcpkg DLLs next to it) | ✅ checked from the unzipped bundle with only System32 + Swift on PATH |
| 4.3 | `xtool sdk install` takes the toolset (with actool/ibtool/momc) and macros server from the bundle (`share/xtool`) | 🔄 code in; a full SDK install from the bundle not run yet (it replaces the SDK) |
| 4.4 | `xtool doctor`: checks every row above, says what is missing and the command that fixes it | ✅ |
| 4.5 | `install.ps1`: plan → one confirmation → winget installs → admin step for Dev Mode/long paths (one UAC prompt) → bundle → PATH → `xtool doctor` → `xtool setup`; `-CocoaPods`, `-ReactNative`, `-Bundle <zip>` (local), idempotent, log file | ⏳ |
| 4.6 | `xtool-setup.exe`: double-click wrapper of install.ps1 | ⏳ later |
| 4.7 | Test on a clean machine: Windows Sandbox (enabling it is a system change: the user's choice) | 🔒 |
| 4.8 | Hosting: GitHub release of the own repo; the URL in `irm …` | 🔒 after 3.2 |
| 4.9 | React Native / Expo layer: npm `xtool-rn` (pod install with the shim, build, install, Metro) | ⏳ after 1.3 |
## 5. The user's list (2026-12-10: items 4–12 except 11)

| # | Item | State |
|---|------|-------|
| 5.4 | Entitlements: Network Extension (array of provider types), Personal VPN, Associated Domains, iCloud, Game Center, Apple Pay, Wallet, Data Protection, Wi-Fi info, Hotspot, AutoFill, ClassKit, HLS low latency, custom protocol, user management turn on their capability for the App ID | ✅ tests; iCloud containers / merchant IDs still assigned in the portal |
| 5.5 | Ctrl+C during build/install | ✅ see 2.3 |
| 5.8 | React Native without `RCT_USE_RN_DEP=0` | ✅ pod install + build with ReactNativeDependencies |
| 5.6 | Faster lldb: the device's shared cache symbols | 🔄 `--sysroot` from `~/.config/xtool/DeviceSupport/<ver> (<build>)/Symbols` in `launch --debug` and VS Code; 27.2.1 (24B156) set up from the IPSW (AEA decrypt with ipsw, APFS via 7-Zip + go-apfs for LZBITMAP files, `ipsw dyld extract --all`: 4760 dylibs, 6.9 GB; Windows lldb resolves `-[NSString length]` in them). `xtool symbols` verified 2026-12-10 over USB: 7.0 GB in 4:18, byte-identical to the IPSW cache (the device keeps it under `/private/preboot/Cryptexes/OS`, plus `usr/lib/dyld`); `xtool apps` verified (App Store = "Apple iPhone OS Application Signing"). On device: the lldb speed-up |
| 5.7 | Wi-Fi: `xtool pair` (remote pairing over USB, PIN), then launch/debug through the network tunnel | 🔄 code in; device check with the user |
| 5.9 | Hot reload on the device (upstream: macOS + simulator through xload) | ⏳ researched 2026-12-11 (iOS 27.2.1 firmware + DDI): Xcode's previews use `PreviewsInjection` (DYLD_INSERT_LIBRARIES, `JIT_BOOTSTRAP_AGENT_CONNECTION_IDENTIFIER`) → `XOJITExecutor` (LLVM ORC executor, out-of-process JIT) → `XOJIT` (16.7 MB on-device JITLink: the host sends .o files, the phone links them); endpoints come through BoardServices from an on-device agent, the app is built as stub + debug dylib. Speaking that protocol is a big reverse-engineering job. Practical route: InjectionIII-style — compile the changed file to a dylib on Windows, sign it with the dev identity, push it into the app container (house_arrest/fileservice), an in-app agent dlopens it and rebinds. Needs the device for the JIT/library-validation rules. Device facts (preview-probe, 2026-12-06): on iOS 27.2.1 `dlopen` of a dev-signed dylib from the data container fails (`code signature invalid`, AMFI); one inside the signed bundle loads. So xload's push-a-dylib scheme doesn't carry over as is. Shipped meanwhile: `xtool dev run --live` (save → rebuild → reinstall → relaunch, state not kept). Next device experiment: the same dlopen with debugserver attached (CS_DEBUGGED), and xload built for iphoneos. |
| 5.10 | XCUITest | 🔄 `dev test` builds UI test runners with their target app (WrappingHStackExample); running on the iPhone with the user |
| 5.12 | Flutter | 🔄 debug: `xtool dev build` of a `flutter create` app gives Runner.app with App.framework (kernel, assets) and Flutter.framework (`xtool flutter-backend` replaces xcode_backend.sh); device run with the user. Release/profile: `flutter-backend` AOT-compiles the kernel with `gen_snapshot` (from `XTOOL_GEN_SNAPSHOT`) into App.framework/App via clang, and uses the `ios-release`/`ios-profile` engine. Flutter ships `gen_snapshot` for iOS only on macOS; on Windows use a prebuilt cross-host one matching the engine revision ([xcross-compilers](https://github.com/Abdelrahman1atef/xcross-compilers), per Flutter release, byte-identical to Apple's). Compiles; the AOT run on the device is still to do (needs running the third-party `gen_snapshot`). |

Also found: build scripts started from cmd/PowerShell had no grep/sed (Git's /usr/bin goes first now,
as in Git Bash); Git's tar in React Native's prebuilt switch (Windows' tar on the scripts' PATH); the
bundle lacked swift-build's resource bundles.

## Rules kept

Nothing on the iPhone without the user there; nothing published without the user's decision; no
history rewriting; Apple ID password and 2FA only typed by the user.
