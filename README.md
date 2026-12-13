<div align="center">

# xtool-windows

**Native iOS development on Windows — no WSL, no Mac.**

[![Windows CI](https://github.com/unkwnunkw0/xtool-windows/actions/workflows/windows.yml/badge.svg?branch=main)](https://github.com/unkwnunkw0/xtool-windows/actions/workflows/windows.yml)
[![Release](https://img.shields.io/github/v/release/unkwnunkw0/xtool-windows?include_prereleases&label=release)](https://github.com/unkwnunkw0/xtool-windows/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE.md)

**English** · [Русский](README.ru.md)

</div>

---

Native Windows 10/11 (x64) port and extended distribution of **[xtool-org/xtool](https://github.com/xtool-org/xtool)** 2.x.  
Build, sign, install, debug, test, and upload iOS apps directly on Windows using Apple's `swift-build` engine and a real iPhone or iPad.

> [!IMPORTANT]
> Based on the experimental `xtool` 2.x architecture. A physical iOS device is required for running and debugging — the iOS Simulator is only available on macOS.

## Quick Install (One Command)

Open **PowerShell** and run:

```powershell
irm https://raw.githubusercontent.com/unkwnunkw0/xtool-windows/main/Windows/install.ps1 | iex
```

The installer automatically:
- installs missing prerequisites via `winget` (Swift 6.4+, Visual Studio C++ Build Tools, Git for Windows, Apple Devices);
- enables **Developer Mode** and **Long Paths** (one UAC prompt if not already enabled);
- downloads and SHA-256-verifies the latest `xtool-windows-x64.zip` into `%LOCALAPPDATA%\xtool`;
- adds `xtool` (and alias `xtoolw`) to your user `PATH` and registers **xtool for Windows** in Windows Installed Apps (with a clean `uninstall.ps1`);
- runs `xtool doctor` to verify the environment.

Optional flags when invoking `Windows/install.ps1` directly: `-CocoaPods`, `-ReactNative`, `-SkipPrereqs`, `-Yes`, `-Bundle <path-to-zip>`.

### Manual ZIP Install

1. Install **Swift 6.4+**, **Visual Studio C++ Build Tools** (with Windows SDK), **Git for Windows**, and **Apple Devices** (Microsoft Store) or iTunes. Enable Developer Mode and Long Paths.
2. Download `xtool-windows-x64.zip` and `xtool-windows-x64.zip.sha256` from [Releases](https://github.com/unkwnunkw0/xtool-windows/releases).
3. Verify the checksum, extract the archive, and add its `bin` folder to `PATH`:

```powershell
Get-FileHash .\xtool-windows-x64.zip -Algorithm SHA256
xtool doctor
```

## First-Time Setup & First App

1. Download `Xcode.xip` from [Apple Developer Downloads](https://developer.apple.com/download/all/) (subject to Apple's terms).
2. Run setup to sign in with your Apple ID and install the Darwin SDK:

```powershell
xtool setup
```

3. Connect and unlock your iPhone/iPad (trust this computer), then create and run your first app:

```powershell
xtool new HelloApp
Set-Location HelloApp
xtool dev run --launch
```

4. Set up one-key **F5 debugging in VS Code** (`lldb-dap`):

```powershell
xtool dev build
xtool dev vscode
```

## Features

- **Native Build System:** Compiles SwiftPM packages (`Package.swift`), Xcode projects (`.xcodeproj`), and workspaces (`.xcworkspace`) into `arm64` iOS apps via Apple's `swift-build` and a patched `ld64.lld` linker.
- **Resources, Extensions & Macros:** Compiles `.xcassets`, `.storyboard`/`.xib`, `.xcdatamodeld` (Core Data), and `.xcstrings` (String Catalogs); supports App Extensions, Widgets, ExtensionKit, App Clips, and SwiftData/Foundation macros.
- **Automatic Signing & Provisioning:** Free or paid Apple ID authentication (`xtool auth`), automatic certificate/App ID/capability/profile provisioning, and bundle signing via `rcodesign`.
- **iOS 17+ CoreDevice Tooling (enabled by default):**
  - USB & Wi-Fi (`xtool pair`) launch and `lldb` debugging (`xtool dev run --debug`, `xtool dev vscode`).
  - Device `dyld` shared-cache symbol download (`xtool symbols`) for faster `lldb` startup and full system frames.
  - Live device log streaming (`xtool logs`) and symbolicated crash reports (`xtool crashes --pull`).
  - On-device `XCTest` / `XCUITest` execution (`xtool dev test`) and rebuild-on-save (`xtool dev run --live`).
  - Screen capture & HID input over CoreDevice with no on-device agent (`xtool control screenshot | tap | swipe | type | button`).
- **TestFlight / App Store Connect Upload:** Direct `.ipa` upload via App Store Connect API (`xtool dev upload`) with no Transporter or `altool`.
- **Cross-Platform Frameworks:** Native Windows shims and build backends for **CocoaPods**, **React Native** (including Hermes), and **Flutter** (Debug JIT and Release/Profile AOT via `XTOOL_GEN_SNAPSHOT`).

## CLI Reference

| Group | Command | Description |
|---|---|---|
| **Setup** | `xtool doctor` | Check prerequisites and print exact fix commands |
| | `xtool setup` | Sign in and install the Darwin SDK from `Xcode.xip` |
| | `xtool auth` / `xtool sdk` | Manage Apple ID / API key auth and Darwin SDK |
| **Dev** | `xtool new <Name>` | Create a new SwiftPM iOS app project |
| | `xtool dev build [--sign] [--ipa]` | Build `.app` or signed `.ipa` |
| | `xtool dev run [--launch \| --debug \| --live]` | Build, sign, install, and run/debug on device |
| | `xtool dev test` | Build and run `XCTest` / `XCUITest` on device |
| | `xtool dev upload` | Build, sign for distribution, and upload to TestFlight |
| | `xtool dev vscode` | Generate `.vscode/tasks.json` and `launch.json` for F5 debugging |
| | `xtool dev build-server` | BSP build server for `sourcekit-lsp` |
| | `xtool ds` | Manage Apple Developer teams, certificates, IDs, profiles |
| **Device** | `xtool devices` / `xtool apps` | List connected devices and installed apps |
| | `xtool install` / `uninstall` / `launch` | Install, remove, or launch apps |
| | `xtool pair` / `xtool symbols` | Pair for Wi-Fi debugging; fetch device system symbols |
| | `xtool logs` / `xtool crashes` | Stream live logs; pull and symbolicate crash reports |
| | `xtool control` | Screenshots, taps, swipes, typing, hardware buttons (iOS 17+) |

Run `xtool --help` or `xtool help <subcommand>` for full options.

## Building from Source

Prerequisites: **Swift 6.4.3+**, **Visual Studio C++ Build Tools** (with Windows SDK), and **Git for Windows**.  
Rust/Cargo is **not** required — prebuilt `rcodesign` and `swift-idevice` Windows binaries are fetched automatically by SwiftPM.

```powershell
git clone https://github.com/unkwnunkw0/xtool-windows.git
Set-Location xtool-windows
. .\Windows\bootstrap.ps1
swift build -c release @XToolWinFlags
```

> Keep the leading `.` when calling `bootstrap.ps1` so environment variables and `@XToolWinFlags` stay in your current PowerShell session.  
> Pass `-ConfigureWindows` from an elevated PowerShell if Developer Mode or Long Paths are not yet enabled.

- **Build & run unit tests:** `./Windows/build.ps1`
- **Package a self-contained ZIP:** `./Windows/package.ps1` (requires Darwin toolset and OpenAppleMacrosServer archives in `Windows/out/`, available in the `windows-inputs-1` release).

## Credits & License

Originally created by [Kabir Oberai](https://github.com/kabiroberai) and contributors at **[xtool-org/xtool](https://github.com/xtool-org/xtool)**.  
Released under the [MIT License](LICENSE.md).
