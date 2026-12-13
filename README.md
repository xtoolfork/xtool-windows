# xtool-windows

**English** ? [???????](README.ru.md)

Native Windows port and extended distribution of **[xtool-org/xtool](https://github.com/xtool-org/xtool)** (v2.x) — build, sign, debug, test, and ship iOS apps natively on Windows 10/11 **without WSL and without a Mac**.

> [!IMPORTANT]
> Based on the experimental `v2.x` architecture of upstream `xtool`. Requires a physical iOS device for running and debugging (iOS Simulator requires macOS).

## Highlights

- **Native Windows Build Pipeline:** Compiles SwiftPM packages (`Package.swift`), Xcode projects (`.xcodeproj`), and workspaces (`.xcworkspace`) into `arm64` iOS apps using Apple's `swift-build` and a patched `ld64.lld` Darwin linker.
- **Resources, Extensions & Macros:** Compiles `.xcassets`, `.storyboard`/`.xib`, `.xcdatamodeld` (Core Data), and `.xcstrings` (String Catalogs); supports App Extensions, Widgets, ExtensionKit, App Clips, and SwiftData/Foundation macros.
- **Automatic Signing & Provisioning:** Sign in with a free or paid Apple ID (`xtool auth`) — automatically provisions certificates, App IDs, capabilities, App Groups, and profiles, and signs bundles via `rcodesign`.
- **iOS 17+ Debugging & Device Tooling (CoreDevice):**
  - Launch and step-debug over USB or Wi-Fi (`xtool pair`, `xtool dev run --debug`, `xtool dev vscode` for one-key `F5` debugging in VS Code with `lldb-dap`).
  - Pull device `dyld` shared-cache symbols (`xtool symbols`) for fast `lldb` startup and full system stack traces.
  - Stream live device logs (`xtool logs`) and pull symbolicated crash reports (`xtool crashes --pull`).
  - Drive the screen over CoreDevice DDI/HID with no on-device agent (`xtool control screenshot | tap | swipe | type | button`).
  - Run `XCTest` / `XCUITest` suites on a connected iPhone (`xtool dev test`) and rebuild/relaunch on save (`xtool dev run --live`).
- **TestFlight Upload:** Upload signed release `.ipa` builds directly to App Store Connect via API (`xtool dev upload`) without Transporter or `altool`.
- **Cross-Platform Frameworks:** Native Windows shims and build backends for **CocoaPods**, **React Native** (including Hermes), and **Flutter** (Debug JIT and Release/Profile AOT via `XTOOL_GEN_SNAPSHOT`).

## Quick Start (Windows)

1. **Prerequisites:**
   - Windows 10/11 (x64) with **Developer Mode** and **Long Paths** enabled
   - [Swift for Windows (6.4+)](https://www.swift.org/install/windows/) and **Visual Studio C++ Build Tools**
   - [Git for Windows](https://gitforwindows.org/) (provides `sh.exe` for build script phases)
   - **Apple Devices** (from Microsoft Store) or iTunes (provides Apple Mobile Device Service / `usbmuxd`)
   - An `Xcode.xip` downloaded from [Apple Developer Downloads](https://developer.apple.com/download/all/)

2. **Install & Verify:**
   When the Windows ZIP is available on the [releases page](https://github.com/unkwnunkw0/xtool-windows/releases), verify its SHA-256, extract it, and add its `bin` folder to your `PATH`. Then run:
   ```powershell
   xtool doctor
   xtool setup
   ```
   `xtool doctor` checks every required component and prints the exact command to fix anything missing. `xtool setup` authenticates your Apple ID and builds/installs the Darwin SDK from `Xcode.xip`.

3. **Create, Build, Run & Debug:**
   ```powershell
   xtool new HelloApp
   cd HelloApp
   xtool dev run --launch
   ```
   For interactive `F5` debugging in VS Code:
   ```powershell
   xtool dev build
   xtool dev vscode
   ```

## CLI Overview

```text
CONFIGURATION SUBCOMMANDS:
  setup                   Set up xtool for iOS development
  doctor                  Check that everything xtool needs is installed
  auth                    Manage Apple Developer Services authentication
  sdk                     Manage the Darwin Swift SDK

DEVELOPMENT SUBCOMMANDS:
  new                     Create a new xtool SwiftPM project
  dev                     Build, run (--launch/--debug/--live), test, upload, vscode, build-server
  ds                      Interact with Apple Developer Services

DEVICE SUBCOMMANDS:
  devices                 List connected iOS devices
  apps                    List installed apps and signing origins
  logs                    Stream a device's live system/app log
  crashes                 List and pull symbolicated crash reports
  install / uninstall     Install or remove apps on a device
  launch                  Launch (or debug) an installed app
  pair                    Pair a device for Wi-Fi launching and debugging (iOS 17+)
  symbols                 Download device system symbols for faster lldb debugging
  control                 Screenshots, taps, swipes, typing, and hardware buttons (iOS 17+)
```

## Building from Source

Install Swift 6.4.3, Visual Studio C++ Build Tools with the Windows SDK, Git
for Windows, and Rust. Enable Developer Mode and long paths. Bootstrap can
enable the two Windows settings with `-ConfigureWindows` from an elevated shell.

```powershell
git clone --branch windows-2.x https://github.com/unkwnunkw0/xtool-windows.git
cd xtool-windows
. ./Windows/bootstrap.ps1
swift build -c release @XToolWinFlags
```

Keep the leading dot. Bootstrap sets up the current PowerShell session, including
the MSVC and Windows SDK environment. It installs the pinned vcpkg dependencies
for a new checkout and applies the Windows dependency patches. Use
`./Windows/build.ps1` to build and run the test suite.

Download the ZIP and its `.sha256` from the
[Windows releases](https://github.com/unkwnunkw0/xtool-windows/releases). Compare
`Get-FileHash ./xtool-windows-x64.zip -Algorithm SHA256` with the release checksum
before extracting. See [Windows/PORTING.md](Windows/PORTING.md) for release inputs
and optional features.

## Credits & License

Originally created by [Kabir Oberai](https://github.com/kabiroberai) and contributors at **[xtool-org/xtool](https://github.com/xtool-org/xtool)**.  
Released under the [MIT License](LICENSE.md).
