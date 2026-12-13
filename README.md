<div align="center">

# xtool-windows

**Native iOS development on Windows — no WSL, no Mac.**

[![CI](https://github.com/xtoolfork/xtool-windows/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/xtoolfork/xtool-windows/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/xtoolfork/xtool-windows?include_prereleases&label=release)](https://github.com/xtoolfork/xtool-windows/releases)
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
irm https://raw.githubusercontent.com/xtoolfork/xtool-windows/main/Windows/install.ps1 | iex
```

The installer automatically:
- installs missing prerequisites via `winget` (Swift 6.4+, Visual Studio C++ Build Tools, Git for Windows, Apple Devices);
- enables **Developer Mode** and **Long Paths** (one UAC prompt if not already enabled);
- downloads and SHA-256-verifies the latest `xtool-windows-x64.zip` into `%LOCALAPPDATA%\xtool`;
- adds `xtool` and `xtoolw` to your user `PATH` and registers **xtool for Windows** in Installed Apps;
- runs `xtool doctor` to verify the environment.

If prerequisites are missing, the CLI stays installed. Follow the reported fixes, run `xtool setup`, then repeat `xtool doctor`. Updates retain the previous folder alongside the new one. Uninstall removes registration and PATH entries. Review and remove retained files manually.

Windows protects XKit's directory storage with user-scoped DPAPI. Existing entries migrate on first read. Older releases cannot read migrated entries and may require a fresh sign-in.

Optional flags when invoking `Windows/install.ps1` directly: `-CocoaPods`, `-ReactNative`, `-SkipPrereqs`, `-Yes`, `-Bundle <path-to-zip>`.

### GUI Installer (`.exe`) & Manual ZIP

- **GUI Installer:** download `xtool-windows-v*-x64-setup.exe` from [Releases](https://github.com/xtoolfork/xtool-windows/releases) and run it (installs to `%LOCALAPPDATA%\xtool`, adds `xtool` / `xtoolw` to `PATH`, and registers in Installed Apps).
- **Manual ZIP:** download `xtool-windows-v*-x64.zip` and its `.sha256` from [Releases](https://github.com/xtoolfork/xtool-windows/releases), verify the checksum, extract, and add `bin` to `PATH`:

```powershell
Get-FileHash .\xtool-windows-v*-x64.zip -Algorithm SHA256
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

## Comparison with Upstream `xtool` (2.x)

| Capability | Upstream `xtool` (2.x) | `xtool-windows` |
|---|---|---|
| **Native Windows (no WSL / `usbipd-win`)** | ❌ WSL only | ✅ Native `xtool.exe` (AMDS USB & Wi-Fi) |
| **Linux & macOS** | ✅ | ✅ (Windows changes isolated via `#if os(Windows)`) |
| **SwiftPM, `.xcodeproj`, `.xcworkspace` (`swift-build`)** | ✅ | ✅ + auto-repair of symlinks & NTFS-invalid paths |
| **Library / framework projects without an app target** | ❌ | ✅ |
| **Resource compilers (`.xcassets`, `.storyboard`, `.xib`, `.xcdatamodeld`, `.xcstrings`)** | ❌ on Linux/WSL *(macOS only)* | ✅ Bundled `actool`, `ibtool`, `momc`, `mapc`, `xcstringstool` |
| **App Extensions, Widgets, ExtensionKit, App Clips** | 🟡 Basic | ✅ Full support + nested entitlement scoping |
| **SwiftData & Foundation macros** | ❌ | ✅ Bundled in `OpenAppleMacrosServer` |
| **Automatic signing & Apple ID 2FA (free & paid)** | ✅ | ✅ + extended App ID capabilities (VPN, Network Extension, iCloud, Wallet, etc.) |
| **iOS 17+ CoreDevice (RSD / DDI / debugserver)** | ❌ *(disabled in upstream)* | ✅ Enabled by default via `swift-idevice` + built-in `iOS_DDI.dmg` unpacker |
| **Step debugging (`lldb` + VS Code F5 `lldb-dap`)** | ❌ on Linux/WSL | ✅ `xtool dev run --debug` + `xtool dev vscode` |
| **Wi-Fi pairing & wireless launch/debug** | ❌ | ✅ `xtool pair` (USB & direct `--address`) |
| **Device system symbols (`dyld` shared cache)** | ❌ | ✅ `xtool symbols` |
| **Live device logs & symbolicated crash reports** | ❌ | ✅ `xtool logs` & `xtool crashes --pull` |
| **Installed apps & signing origin inspection** | ❌ | ✅ `xtool apps --details` |
| **Remote screen capture & HID control (no device agent)** | ❌ | ✅ `xtool control` (`screenshot`, `tap`, `swipe`, `type`, `button`) |
| **On-device `XCTest` / `XCUITest`** | ❌ | ✅ `xtool dev test` |
| **Rebuild & relaunch on save (device)** | ❌ *(macOS Simulator only)* | ✅ `xtool dev run --live` |
| **Direct TestFlight / App Store Connect upload** | ❌ | ✅ `xtool dev upload` (with `0755` ZIP Unix modes) |
| **CocoaPods + React Native (Hermes)** | ❌ on Windows | ✅ Native shims (`Windows/cocoapods/`) + emulated `rsync` |
| **Flutter (Debug JIT & Release/Profile AOT)** | ❌ | ✅ `xtool flutter-backend` (AOT via `XTOOL_GEN_SNAPSHOT`) |
| **Environment diagnostics & one-line installer** | ❌ | ✅ `xtool doctor` + `install.ps1` (PATH + Windows Installed Apps) |
| **iOS Simulator + Hot Reload (`--watch`)** | ✅ *(macOS only)* | 🟡 *(macOS only; use physical device + `--live` on Windows)* |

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

## Flutter & React Native

### Flutter (iOS on Windows)

`xtool dev build` automatically discovers `ios/` from the Flutter project root, intercepts macOS-only `xcode_backend.sh` build phases, and runs them natively via `xtool flutter-backend`:

```powershell
# From your Flutter project root:
flutter pub get
xtool dev build
```

- **Debug:** produces `Runner.app` with `Flutter.framework` (JIT) and `App.framework` (Dart kernel + assets).
- **Release / Profile (AOT):** set `XTOOL_GEN_SNAPSHOT` to a Windows-host `gen_snapshot.exe` targeting iOS `arm64` matching your Flutter engine revision (`<flutter>/bin/internal/engine.version`, e.g. from `xcross-compilers`), then run `xtool dev build -c release`.

### React Native & CocoaPods

Install Ruby/CocoaPods + Node.js and configure the Windows CocoaPods shim automatically:

```powershell
.\Windows\install.ps1 -CocoaPods -ReactNative
```

Then from your React Native project root (`xtool dev build` auto-discovers `ios/`):

```powershell
npm ci
pod install --project-directory=ios
xtool dev build
```

`xtool` bundles the CocoaPods Windows shim (`share/cocoapods/xtool_cocoapods_windows.rb`, loaded via `RUBYOPT`), POSIX tool wrappers (`xcrun`, `ld`, `ipconfig`), and built-in `rsync` emulation so `pod install` and Hermes JS bundling work natively on Windows.

## Building from Source

Prerequisites: **Swift 6.4.3+**, **Visual Studio C++ Build Tools** (with Windows SDK), and **Git for Windows**.  
Rust/Cargo is **not** required — prebuilt `rcodesign` and `swift-idevice` Windows binaries are fetched automatically by SwiftPM.

```powershell
git clone https://github.com/xtoolfork/xtool-windows.git
Set-Location xtool-windows
. .\Windows\bootstrap.ps1
swift build -c release @XToolWinFlags
```

> Keep the leading `.` when calling `bootstrap.ps1` so environment variables and `@XToolWinFlags` stay in your current PowerShell session.  
> Pass `-ConfigureWindows` from an elevated PowerShell if Developer Mode or Long Paths are not yet enabled.

- **Build & run unit tests:** `./Windows/build.ps1`
- **Package a self-contained ZIP:** `./Windows/package.ps1` (requires Darwin toolset and OpenAppleMacrosServer archives in `Windows/out/`, available in the `windows-inputs-1` release).

## Code Signing Policy

Free code signing is provided by [SignPath.io](https://signpath.io/), certificate by [SignPath Foundation](https://signpath.org/).

- **Committers and reviewers:** repository maintainers under the [`xtoolfork`](https://github.com/xtoolfork) organization.
- **Privacy:** `xtool-windows` does not collect or transmit telemetry. Network requests are made only to Apple Developer services, GitHub Releases, or URLs explicitly configured by the user.

## Credits & License

Originally created by [Kabir Oberai](https://github.com/kabiroberai) and contributors at **[xtool-org/xtool](https://github.com/xtool-org/xtool)**.  
Released under the [MIT License](LICENSE.md).
