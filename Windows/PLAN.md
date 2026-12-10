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
| 1.9 | Flutter | ⏳ last | needs `gen_snapshot` for Windows → iOS arm64 (cross-built Dart SDK); highest risk |

## 2. Hardening

| # | Item | State |
|---|------|-------|
| 2.1 | Code review findings (opencode) | ✅ fixed or answered in `opencode_for_claude/claude-responses.md` |
| 2.2 | Unit tests compile and pass on Windows (debug build) | ✅ 152 tests in 24 suites pass (`validateXcode` cancels without an Xcode.app, as on Linux) |
| 2.3 | Ctrl+C behaviour checked at runtime | ⏳ |
| 2.4 | Resource compilers (actool, ibtool, momc, ...) installed into the SDK by `xtool sdk install` instead of copied by hand | ⏳ |
| 2.5 | One setup script: Swift, vcpkg libs, Ruby + CocoaPods + MSYS2 curl, SDK | ⏳ |
| 2.6 | `xtool.exe` exits 0xC0000135 without the Swift runtime on PATH: ship the runtime DLLs next to it | ⏳ |

## 3. Release

| # | Item | State |
|---|------|-------|
| 3.1 | Commits per area (port, dev test, dev upload, CocoaPods/RN), `Package.resolved` left out | ⏳ (commit allowed) |
| 3.2 | Own repo `xtool-windows`, private first; 14 dependency forks with `windows` branches; Package.swift on the forks; real `Package.resolved` | 🔒 the user's "yes", `gh auth login` by the user |
| 3.3 | Windows CI (`windows-latest`: build + tests) | ⏳ after 3.2 |
| 3.4 | README for Windows: install, first app, CocoaPods/RN, limits (no simulator) | ⏳ |
| 3.5 | Packaged release: zip/installer with `xtool.exe`, runtime DLLs, `xtool-emulate-tool.exe`, `swift_idevice.dll`, CocoaPods shim | ⏳ |
| 3.6 | Public | 🔒 |

## Rules kept

Nothing on the iPhone without the user there; nothing published without the user's decision; no
history rewriting; Apple ID password and 2FA only typed by the user.
