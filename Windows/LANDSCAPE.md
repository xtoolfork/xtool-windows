# Обзор решений для iOS без Mac / iOS development without a Mac

**Русская сводка.** Это исследовательская заметка, а не таблица готовых возможностей xtool. Сведения и ссылки собраны 2026-12-10 и могут устареть; текущий статус реализации и проверенные ограничения смотрите в [PORTING.md](PORTING.md). Для использования сторонних проектов проверяйте их лицензии и актуальное состояние.

**English summary.** This is a research snapshot, not a feature matrix for xtool. Sources were collected on 2026-12-10 and may become outdated; see [PORTING.md](PORTING.md) for the current implementation status and verified limitations. Check third-party licenses and current project status before adopting them.

Open-source projects unless noted.

## XCTest on a device

| Project | What it has | Use for us |
|---|---|---|
| [jkcoxson/idevice](https://github.com/jkcoxson/idevice) (Rust; vendored in `swift-idevice/third_party/idevice`) | `services/dvt/xctest`: full XCTest/XCUITest runner over instruments + testmanagerd, iOS 11+ (lockdown) and 17+ (RSD tunnel), test event listener; ~3.5k lines. [PR #141](https://github.com/jkcoxson/idevice/pull/141) fixes the IDE channel on iOS 11-16 (dtxproxy) | **Base for `xtool test`**: expose it through swift-idevice's FFI, report events |
| [danielpaulus/go-ios](https://pkg.go.dev/github.com/danielpaulus/go-ios) (Go) | `runxctest` (.xctestrun), testmanagerd, Windows/Linux/macOS; iOS 17+ needs `ios tunnel start` (wintun.dll on Windows) | Reference for protocol details |
| [appium-xcuitest-driver](https://github.com/appium/appium-xcuitest-driver/blob/master/docs/guides/remotexpc-tunnels-real-devices.md?plain=1) | Real devices from Windows/Linux through remotexpc, iOS 18+, WDA preinstalled | UI automation only |
| [fbidb XCTestBootstrap](https://fbidb.io/docs/test-execution/) | Logic / application / UI tests, DTX client (macOS) | Reference: kinds of test runs |

Building tests: the SDK already has `XCTest.framework`, `XCTestCore`, `XCTestSupport`, `XCTAutomationSupport` (real Mach-O, iPhoneOS platform) and `libXCTestBundleInject.dylib`, `libXCTestSwiftSupport.dylib`.

## App Store / TestFlight upload

| Project | What it has |
|---|---|
| App Store Connect API `POST /v1/buildUploads`, `/v1/buildUploadFiles` (asset `com.apple.ipa`, part operations, then commit) | Official upload without Transporter/altool. Described in [hot-updater PR #1601](https://github.com/gronxb/hot-updater/pull/1601) |
| [MobAI-App/ios-builder](https://github.com/MobAI-App/ios-builder) | Uploads and submits to TestFlight/App Review through that API from Windows/Linux/macOS (reads bundle ID, version, build from the IPA) |
| Apple Transporter (Docker on Linux), Expo `eas submit` (hosted), AppUploader (closed) | Alternatives |

xtool already has App Store Connect API keys (`ASCKey`, JWT) and the generated types include `buildUploads`; the client generation filter (`Sources/DeveloperAPI/openapi-generator-config.yaml`) only takes BundleIds, Certificates, Devices, Profiles. Needs a paid account: distribution certificate + App Store profile, and an app record in App Store Connect.

## SwiftUI previews / hot reload on a device

| Project | What it has |
|---|---|
| [kimikr/peek](https://github.com/kimikr/peek) | SwiftUI previews on a real iPhone, built on **Linux with xtool's toolchain and Darwin SDK**; phone app installed with SideStore/AltStore; body-only edits patched in place (1-3 s, state kept) |
| [JonathanInTheClouds/omarchy-ios-kit](https://github.com/JonathanInTheClouds/omarchy-ios-kit) | iOS dev on Linux on top of xtool: build, run, debug, InjectionIII-style hot reload on a device |
| xtool `HotReloader` (macOS only, simulator, xload + `ENABLE_XOJIT_PREVIEWS`) | Ours; per-file recompile and dylib interposing |
| [johnno1962/HotReloading](https://github.com/johnno1962/HotReloading), InjectionIII, [krzysztofzablocki/Inject](https://github.com/krzysztofzablocki/Inject/blob/1.4.0) | Device injection, but driven from a Mac |
| [tornikegomareli/swapify](https://github.com/tornikegomareli/swapify), [kitlangton/hot-reload-kit](https://github.com/kitlangton/hot-reload-kit), [banjun/SwiftHotReload](https://github.com/banjun/SwiftHotReload) (`@_dynamicReplacement`) | Mac/simulator |

SDK has `libPreviewsJITStubExecutor.a` (Xcode's previews executor).

## Simulator

[x86sim](https://github.com/dredozubov/x86sim): boots the real iOS 27 simulator on Linux by translating it (GPL-3.0, early). macbox, Docker-OSX: macOS VMs.

## Flutter, React Native

- Flutter: the AOT compiler `gen_snapshot` (Dart → iOS arm64) ships only for macOS hosts, so most CI uses a cloud Mac (Codemagic, [Xeno-CI](https://github.com/Xeno-CI/flutter-ios-without-mac) box). But it cross-builds from the Dart SDK: [xcross-compilers](https://github.com/Abdelrahman1atef/xcross-compilers) and [xcross_gen_snapshot](https://github.com/arxdeus/xcross_gen_snapshot) publish a Windows/Linux-host `gen_snapshot` per Flutter release, CI-checked byte-identical to Apple's macOS compiler on the `flutter create` app. xtool's release/profile path uses one via `XTOOL_GEN_SNAPSHOT` (see PLAN 5.12).
- React Native: all found routes use a remote Mac (EAS, Xeno-CI box, VibeView, Macless). Native-side build = CocoaPods + Xcode project, which xtool now partly handles.

## Commercial / closed

kxbuild (Windows/Linux/macOS, VS Code, RN/Flutter/Unity/MAUI, App Store upload, XCTest), Codemagic, Expo EAS, MacinCloud.
