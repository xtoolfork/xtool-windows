# xtool на Windows: состояние порта и журнал

Здесь приведены актуальная сводка, инструкции сборки и подробный журнал реализации. Заметки ниже датированы временем проверок; исторические утверждения о локальных ветках, тестах и артефактах не означают, что эти проверки повторялись сегодня.

## Актуально на 2026-12-12

- Для разработки используйте `Windows/bootstrap.ps1`, `Windows/build.ps1` и `Windows/package.ps1` в PowerShell. Старые `.sh`-скрипты в `Windows/` не являются штатной точкой входа на Windows.
- Bootstrap требует Swift 6.4+, MSVC x64 и Windows SDK, Git for Windows, включённые Developer Mode и длинные пути. `-ConfigureWindows` меняет системные настройки и требует повышенных прав.
- Bootstrap закрепляет ревизию vcpkg, устанавливает Windows-порты и применяет 15 патчей к SwiftPM-пакетам. Папка `Packages/` генерируется локально и отсутствует в чистом клоне.
- `Windows/build.ps1` собирает тестовый runner и запускает Swift Testing. Локально проходили 172 теста в 30 наборах; актуальный статус CI смотрите во вкладке [Actions](https://github.com/unkwnunkw0/xtool-windows/actions).
- `.github/workflows/windows.yml` выполняет сборку и тесты. Теговый Windows-релиз в `.github/workflows/release.yml` требует заранее подготовленных архивов и переменных `XTOOL_WINDOWS_*`; это не подтверждает, что ZIP уже собран с нуля или опубликован.
- `Windows/package.ps1` упаковывает Release-бинарники, их DLL-зависимости, CocoaPods shim и входные SDK-архивы; выполняет smoke-check `xtool --version` и `xtool doctor`, затем пишет ZIP и SHA-256.
- `Package.swift` пока использует схему с патчами. Перед переключением на форки нужно подтвердить публикацию веток и сверить URL и ревизии.

## Сборка и упаковка

В PowerShell, при установленных Swift 6.4+, Git for Windows, MSVC x64 Build Tools, Windows SDK и Rust/Cargo:

```powershell
. ./Windows/bootstrap.ps1
swift build -c release @XToolWinFlags
./Windows/package.ps1
```

Bootstrap проверяет Developer Mode и длинные пути (`-ConfigureWindows` включает оба параметра из PowerShell с повышенными правами), загружает окружение vcvars64, настраивает vcpkg, pkg-config, Swift runtime DLL и patched SwiftPM checkouts. Для сборки и тестов используйте `./Windows/build.ps1`. Если политика выполнения PowerShell блокирует локальные скрипты, запустите PowerShell с `-ExecutionPolicy Bypass`.

Локальная упаковка требует `toolset-windows-x86_64.tar.gz` и `OpenAppleMacrosServer-windows-x86_64.tar.gz` в `Windows/out/`. Для release workflow поместите эти файлы во входной GitHub Release этого репозитория и задайте Actions repository variables:

- `XTOOL_WINDOWS_INPUT_TAG`
- `XTOOL_WINDOWS_TOOLSET_SHA256`
- `XTOOL_WINDOWS_OAM_SHA256`
- `XTOOL_WINDOWS_RCODESIGN_SHA256`
- `XTOOL_WINDOWS_IDEVICE_SHA256`
- `XTOOL_WINDOWS_IDEVICE_SOURCE_SHA256`

Во входном релизе также должны быть файлы:

```text
toolset-windows-x86_64.tar.gz
OpenAppleMacrosServer-windows-x86_64.tar.gz
RCodesignBinary-windows-x64.artifactbundle.zip
CIdeviceBinary-windows-x64.artifactbundle.zip
swift-idevice-source.zip
```

Workflow сверяет SHA-256 до распаковки artifact bundles. Закрытый входной релиз поддерживается, если у workflow есть к нему доступ. Для сборки asset catalogs, storyboards и Core Data модели включите resource compilers в toolset archive. Локально компилятор можно передать параметром `-ResourceTools <путь-к-actool.exe>`.

`Windows/build-rust-artifacts.ps1` создаёт два Windows-архива Rust-библиотек и файлы контрольных сумм. Для скачивания опубликованных артефактов задайте `XTOOL_RCODESIGN_URL` и `XTOOL_RCODESIGN_SHA256`; в checkout swift-idevice также задайте `XTOOL_IDEVICE_URL` и `XTOOL_IDEVICE_SHA256`. Для включения swift-idevice из соседнего checkout задайте `XTL_IDEVICE=1`; для другого пути используйте `XTL_IDEVICE_PATH`.

## English: current setup

Use `Windows/bootstrap.ps1`, `Windows/build.ps1`, and `Windows/package.ps1` from PowerShell. Bootstrap requires Swift 6.4+, Git for Windows, MSVC x64 Build Tools, the Windows SDK, Developer Mode, and long paths. `-ConfigureWindows` changes system settings and requires an elevated PowerShell. Bootstrap pins vcpkg, installs the Windows ports, and applies 15 SwiftPM patches; `Packages/` is generated locally and is not in a clean clone.

`Windows/build.ps1` builds the test runner and runs Swift Testing. Locally, 172 tests in 30 suites passed; see [Actions](https://github.com/unkwnunkw0/xtool-windows/actions) for the latest CI status. `Windows/package.ps1` collects the Release binaries and DLL dependencies, CocoaPods shim, and SDK archives, runs `xtool --version` and `xtool doctor`, then writes the ZIP and SHA-256 file. This does not imply a clean-machine release has already been published.

For local packaging, put `toolset-windows-x86_64.tar.gz` and `OpenAppleMacrosServer-windows-x86_64.tar.gz` in `Windows/out/`. The tag workflow also needs `RCodesignBinary-windows-x64.artifactbundle.zip`, `CIdeviceBinary-windows-x64.artifactbundle.zip`, and `swift-idevice-source.zip` in the input GitHub Release. Configure `XTOOL_WINDOWS_INPUT_TAG` and the six SHA-256 variables listed above in repository Actions variables. The workflow verifies each hash before extracting the artifact bundles. Include resource compilers in the toolset for asset catalogs, storyboards, and Core Data models.
## Done

### xtool itself
| File | Change |
|---|---|
| `Package.swift` | Subprocess for `.windows` too; AsyncHTTPClient, OpenAPIAsyncHTTPClient, WebSocketKit for `.windows` (the Linux HTTP stack, not URLSession, for parity: Apple G2/G3 roots, `XTL_HTTP_PROXY`, `XTL_DISABLE_TLS_VALIDATION`, timeouts, WebSocket) |
| `XKit/HTTPClientProtocol/AsyncHTTPClient+HTTP.swift` | `#if os(Linux) \|\| os(Windows)` |
| `XKit/HTTPClientProtocol/URLSession+HTTP.swift` | `#if !os(Linux) && !os(Windows)` |
| `XKit/Installation/DDIMounter.swift` | `canImport(FoundationNetworking)`; same (unfinished) path as Linux — see Not done |
| `XUtils/DispatchInput.swift` | Dispatch on Windows takes a HANDLE: `_get_osfhandle(fd)` (as `Int`) |
| `XUtils/System+Utils.swift` | `writeAllWaiting`: no `poll` (CRT fds never nonblocking on Windows); `tryLock` = `LockFileEx` (whole file, released on close/exit, like `flock`) |
| `XUtils/XToolCache.swift` | cache in `%LOCALAPPDATA%\xtool` |
| `XUtils/Subprocess+Utils.swift` | `.signaled` only off Windows (no signals there) |
| `XCLIUtils/Console.swift` | the old untested Windows branch fixed: `WinSDK`; echo off on the stdin console via `GetStdHandle`/`Get/SetConsoleMode`, plain read when stdin is redirected; `await` |
| `XToolSupport/BuildSessionManager.swift` | `setenv` = `_putenv_s` (CRT + process env, inherited by children); `PATH` found case-insensitively, `;` separator |
| `XToolSupport/EmulatedTools+Live.swift` | `.custom([:])` (Windows' custom environment is a dictionary); `.signaled` off Windows |
| `XToolSupport/SDKBuilder.swift` | `FileDescriptor.open(FilePath(...))` (UTF-16 paths) |
| `FileSystemMonitoring/FileSystemMonitor+Windows.swift` (new) | `ReadDirectoryChangesW`, recursive like FSEvents, absolute paths, overlapped I/O so it stops cleanly. (Its only user today, hot reload, needs `simctl` = macOS.) |

### Dependencies (`swift package edit`, patches in `Windows/patches/`)
| Package (pinned rev) | Problem on Windows | Fix |
|---|---|---|
| PathKit `3bfd273` | `glob`/`fnmatch` (POSIX), `C:\` not absolute | own `*`/`?` glob in the last component, wildcard match, Windows absolute paths |
| XcodeProj `b505c06b` | `glob`; (all platforms) Xcode 26's named `dstSubfolder` ignored | uses PathKit's glob on Windows; `dstSubfolder` mapped like `dstSubfolderSpec` |
| swift-rcodesign `08650ab` | prebuilt Rust lib has no Windows slice; entitlement scopes for extensions never matched (`/` vs `\`) | `Windows/build-rcodesign.sh` builds it (cargo, `x86_64-pc-windows-msvc`), merges windows-targets import libs; local artifactbundle on Windows; links bcrypt, advapi32, ntdll, userenv, ws2_32, dbghelp, legacy_stdio_definitions |
| xtool-core `154d721` | `!os(Linux)` meant "Apple" (ListFormatter, Progress.performAsCurrent) | `canImport(Darwin)` |
| combine-schedulers `114354e` | lock is Darwin/pthread only | `SRWLOCK` lock on Windows (trait stays on) |
| unxip `6c39905` | POSIX file writing, getopt, cpio.h, LLP64 zlib types | `WindowsDisk.swift`: Win32 writes with `\\?\` long paths, hard links, unprivileged symlinks (+ fix-up of directory links at the end); lzma/zlib from vcpkg (`lzmaWindows`, `zlibWindows` module maps, `libz.lib`); DispatchIO on HANDLE; cpio constants/MAGIC; `uLongf` in zlib calls; getopt-only code excluded from the library on Windows; names with `:*?"<>|` (Xcode 27 has 5572, all `:` in Perl man pages like `Crypt::OpenSSL::RSA.3pm`) map to U+F000+code as Cygwin/WSL do, in names and symlink targets |
| swift-nio-extras `4144933` | zconf hard-codes `unistd.h` (`#if 1` from ./configure); `UInt` passed as zlib's `uLong` (32-bit on Windows) | `#if !defined(_WIN32)`; `cnioextras_z_uLong(...)` |
| async-http-client `4c005f95` | `strptime`, `newlocale`, `timegm` for cookie dates; `#error` for unknown OS; `Glibc.pow` | C `strptime` subset (the formats AHC uses, English like the POSIX locale), `_mkgmtime`; `CRT`/`WinSDK` imports (`inet_pton`), `CRT.pow` |
| swift-nio-ssl `322f3c2a` | `#error("unsupported os")` in 8 files; `long` is 32-bit; `opendir`/`readdir`; `inet_ntop` size type | `CRT`/`WinSDK` imports (`errno` lives in `CRT`); `VirtualLock`/`VirtualUnlock` for mlock; `GetFileAttributesW` for the stat/lstat checks; `FindFirstFileW`/`FindNextFileW` for directory listing; `Int(...)`/`CLong(...)` around BoringSSL `long`s; **platform trust = Windows ROOT store** (`WindowsCABundle.swift`, CryptoAPI → BoringSSL X509_STORE); links crypt32 |

| swift-llbuild `cb8b25e3` (xtool-org fork, `release/6.4.x`) | the process execution hook calls `POSIXEnvironment::getEnvp()`, which exists only off Windows | a UTF-8 `getEnvp()` on Windows too, beside `getWindowsEnvp()` |
| websocket-kit `90bbbda` | `ChannelOptions.socket(IPPROTO_TCP, TCP_NODELAY)`: NIO hides raw socket options on Windows | postfix `#if os(Windows)` in the bootstrap chain: `ChannelOptions.tcpOption(.tcp_nodelay)` |
| swift-crypto `c2cbadd7` + swift-nio-ssl | link: BoringSSL x86-64 asm vendored only for ELF/Mach-O (none for Windows x86-64) → undefined `aes_hw_*`, `ChaCha20_*`… | `OPENSSL_ASM_INCOMPATIBLE` (→ `OPENSSL_NO_ASM`) for Windows x86-64 in `*_target.h`: the C implementations. (A NASM/COFF build of the asm would be faster: later.) |
| swift-build `99791cd6` | Touch: `cmd /c copy /b <abs> +,,` copies into the working directory (a bundle: all its files, flat; seen as stray `Info.plist`/`PkgInfo`/binary in the project root after clean builds); `__XCODE_BUILT_PRODUCTS_DIR_PATHS` split at `:`; tool lookup by name doesn't try `.exe`; `com.apple.<tool>.version` key taken from `actool.exe`; `AbsolutePath("/private")!` traps (Core Data codegen) | Touch via `powershell -EncodedCommand` setting `LastWriteTime` (`touch -c`, files and directories); split at `Path.pathEnvironmentSeparator`; `StackedSearchPath.lookup` also tries `<name>.exe`; key from the basename without `.exe`; `prependingPrivatePrefixIfNeeded` is the identity on Windows; script phases: `sh.exe` from Git for Windows, no `:` in the script file name. See "Resource compilers", "Real Xcode projects" |
| swift-nio-ssl (link) | `p_thread_callback_boringssl` defined by both BoringSSL copies (Windows-only TLS callback, missing from the generated prefix list) | prefixed in `crypto/thread_win.cc` |

Link environment: swift-nio-extras links `zlib.lib` on Windows; vcpkg names it `libz.lib`. `env.sh` adds
`-Xswiftc -L<xtool-win-tools>/lib` where a copy named `zlib.lib` lives. (Setting `LIB` instead breaks the MSVC
library lookup.)

Verified so far (compile): unxip, PathKit, XcodeProj, rcodesign, xtool-core, CombineSchedulers, swift-nio,
nio-extras, **swift-nio-ssl and AsyncHTTPClient** (`swift build --target AsyncHTTPClient` exit 0).
Full `swift build`: **exit 0, `xtool.exe` built** (debug, `.build/out/Products/Debug-windows-x86_64/xtool.exe`,
~360 MB with debug info). Runs: `xtool --version` (`4f542c6…-dirty`), `xtool --help` lists every subcommand.
`xtool devices` starts, talks to Apple Mobile Device Service (127.0.0.1:27015, service running) and waits:
no iPhone was plugged in at the time (Windows listed no Apple PnP device) — to re-test with one.
Runtime needs the vcpkg DLLs on PATH (`env.sh` adds `vcpkg/installed/x64-windows/bin`).

## Not done (in order)

1. ~~Finish the build~~ — done, `xtool.exe` links and runs.
2. ~~`FileSystemMonitoring` for Windows~~ — written and compiled; not yet exercised at runtime.
   Upstream bug seen on the way: the Linux implementation declares `liveValue` but never conforms
   `FileSystemMonitor` to `DependencyKey` (the Mac one does), so on Linux the live value is never used.
3. **Runtime check**, command by command vs Linux: `auth login/status/logout`, `ds teams/devices/certificates/identifiers/profiles`,
   `anisette`, `sdk build|install|status|update|remove`, `new`, `dev build|run|generate-xcode-project|build-server`,
   `devices`, `install`, `launch`, `uninstall`, `setup`.
   Checked so far (Release build, 2026-12-10): `--version`, `--help`, `auth status`, `sdk status`,
   `ds teams|certificates|identifiers|devices|profiles` (all list correctly), `devices` (waits until the
   phone is reachable, then `<device> [usb]`), `dev build`, `dev build --sign`, `dev run` (PetNote,
   Ice Cubes). Not yet: `auth login|logout`, `ds anisette`, `sdk build|install|update|remove`, `new`,
   `install`, `launch`, `uninstall`, `setup`. Also checked: `new` (+ `dev build` of it, 12 s with the
   shared SDK module cache), `dev generate-xcode-project`, `ds anisette`.
   - `.bsp/xtool.json` launched the build server with `/usr/bin/env xtool`, which Windows lacks: now the
     running xtool.exe's own path (`LSPConfig`, Windows); a stale file xtool generated is refreshed.
   - `dev build-server` answered nothing on Windows: the C runtime opens stdout in text mode, so every
     `Content-Length: N\r\n\r\n` went out as `\r\r\n\r\r\n` and no client could parse a frame. stdout is
     switched to binary for the build server (`_setmode`); `build/initialize` now gets its reply
     (2026-12-10). Testing it: xtool.exe needs the Swift runtime on PATH, or it exits 0xC0000135 silently. Known suspects:
   - `LSPConfig.swift`: `"/usr/bin/env", "xtool"` as the build-server argv;
   - `DarwinSDK.swift`: XDG / home paths for the SDK location;
   - `SDKBuilder`: Linux-only tools/paths when building the SDK; Windows-host linker (`ld64.lld.exe`, `llvm-lib`, see upstream PR #330);
   - iOS builds via SwiftBuild on a Windows host: `swift-autolink-extract` vs Mach-O objects;
   - libimobiledevice ↔ Apple Mobile Device Service (usbmuxd on `127.0.0.1:27015`);
   - vcpkg DLLs next to `xtool.exe` (or on PATH) for distribution;
   - WebSocket (anisette) over NIO on Windows.
4. **On-device debugging (iOS 17+)** — a *new* feature, not a port: upstream `DDIMounter.swift` is wrapped in
   `#if false` on every platform (macOS too) and nothing calls it, so there is nothing to restore for parity.
   Plan: `%USERPROFILE%\projects\swift-idevice` (Swift bindings over the Rust `idevice` FFI) and its
   `docs/xtool-integration.md`. Step S2 is done in this tree (see "DDI capture" below); S0/S3+ need a device.
5. **Packaging into forks**: one fork per dependency, branch `windows` = upstream + one commit per fix
   (`subsystem: imperative description`); xtool fork's `Package.swift` points at them until upstream merges;
   CI on `windows-latest` + Linux + macOS. Then PRs upstream (smallest first: nio-extras, xtool-core,
   combine-schedulers, AHC, PathKit/XcodeProj, unxip, nio-ssl, rcodesign Windows slice).
6. Restore `Package.resolved` (swift package edit drops the edited pins) before committing.
7. **Asset catalogs (`.xcassets`)**: without a compiler, at parity with Linux, i.e. unsupported: swift-build
   plans CompileAssetCatalog and fails on `actool --version` ("…/actool is not an executable file" here,
   upstream #310 on WSL). Upstream closed #123 as wontfix (actool is proprietary); the direction since
   is xtool-org/AssetKit compiled in the Packer (#219, draft #325, both open, dev builds only per
   AssetKit#3). **Now working opt-in** with SweetPad's actool/ibtool/momc in `toolset/bin` (see
   "Resource compilers"); no xtool code involved, so it stays compatible with upstream's AssetKit route.
   Open: on-device check of the compiled resources; how to ship the tools (SDK build step? separate download?).

## Darwin SDK on a Windows host (`xtool sdk install|build`)

Upstream's SDK has three Linux-only parts; each now has a Windows branch, the Linux path is untouched:

| Part | Linux (upstream) | Windows |
|---|---|---|
| toolset `bin/` | `darwin-tools-linux-llvm` tarball `toolset-<arch>.tar.gz`: patched LLVM (xtool-org/llvm-project), multicall `llvm` + links `ld64.lld`, `lipo`, `dsymutil`, `llvm-objcopy`, `llvm-lib` script (→ `libtool-darwin`) | asset `toolset-windows-<arch>.tar.gz` from the same release (**not published upstream yet** → `Windows/build-darwin-tools.sh` builds it with MSVC from the same llvm-project commit, and `XTL_TOOLSET_TARBALL` points xtool at it): separate `ld64.lld.exe` (lld), `lipo.exe`, `dsymutil.exe`, `llvm-objcopy.exe`, `llvm-lib.exe` (= llvm-libtool-darwin). Replaces the first approach (copying the host Swift toolchain's tools), which can't link for iOS (stock lld refuses the platform and can't read Xcode 27 TBDs; its `llvm-lib` is the COFF librarian) |
| emulated `strip`/`bitcode_strip` | `#!/bin/sh` script + symlinks | copies of `xtool-emulate-tool.exe`, a new tiny C product (`Sources/xtool-emulate-tool/main.c`) that does what the script does (`"$XTL_LOOPBACK_PATH" _emulate "$0" "$@"`, via `CreateProcessW` keeping the raw argument quoting); must sit next to `xtool.exe`. `EmulatedTools` drops `.exe` when matching tool names |
| `OpenAppleMacrosServer` | release asset `OpenAppleMacrosServer-<arch>.tar.gz`, stubs `lib<X>.so` | asset `OpenAppleMacrosServer-windows-<arch>.tar.gz` (**not published upstream yet** → `Windows/build-oam.sh` builds it from the v1.4.1 checkout, unmodified sources, and `XTL_OAM_TARBALL` points xtool at it); `.exe`; stubs `<X>.dll` (**name to be verified** with a macro build) |

Also: `BuildCoordinator` spells tool paths with `.exe` on Windows (`ld64.lld` already has an "extension", so
Windows would not add one); `fetchTarball` uses the system `tar.exe` (Git's GNU tar reads `C:` as a host) and a
FileManager copy for directory overrides (no `cp`/`chmod`); **`Toolchain.swift`**: swiftc reports
`…\usr\lib\swift` with backslashes, which failed the suffix check ("Unexpected toolchain resource path") —
normalised to `/` on Windows. That bug would have broken every `xtool dev` on Windows.

Seen on the way: the first `sdk install` died at 80% of the toolset download with NIO
`StreamClosed(… HTTP2ErrorCode ProtocolError)`, while `curl` fetched the same file fine. Not investigated yet
(Windows NIO/HTTP2 bug or network); matters for every other download (auth, anisette, ds). → Not done.

## Developer disk image in the SDK (feature work, epoch 7)

Xcode 27 has **no** `Contents/Resources/CoreDeviceDDIs` (the first attempt assumed it and found nothing). The
iOS DDI ships in `Contents/Resources/Packages/XcodeSystemResources.pkg` (what Xcode installs on first launch),
as `Library/Developer/CoreDevice/CandidateDDIs/iOS_DDI.dmg` (34 MB, build 27B52) — a UDIF image (zlib chunks)
of an HFS+ volume holding `Restore/BuildManifest.plist`, two cryptex images, their `.trustcache`,
`Restore.plist`, and `version.plist`: exactly what personalized mounting needs.

`Sources/XToolSupport/DeveloperDiskImages.swift` (new, platform-neutral, no `hdiutil`): reads the pkg with
unxip (`XIP.transform(_:member: "Payload")` — new in our unxip, plus `DefaultDecompressor.Zlib` made public),
then minimal UDIF and HFS+ readers, and writes the volume's files to `<bundle>/DeveloperDiskImages/iOS/`.
Falls back to `Contents/Resources/CoreDeviceDDIs/iOS_DDI.dmg` for older Xcodes (layout unverified); none →
logged and skipped. Called in all four build paths before Xcode's `Resources` is cleaned up.
`DarwinSDK.iOSDeveloperDiskImageDirectory`. `sdkEpoch` 6 → 7.
Verified on Windows: output byte-identical to an independent (Python) extraction.
Not done: `sdk update` builds from the already-cleaned Xcode copy, so it carries no DDI (keep the old one).

## Other SDK-build fixes found with Xcode 27.2 on Windows

Status 2026-12-09: `xtool sdk build Xcode_27.2.xip …` **completes** (iPhoneOS/iPhoneSimulator/MacOSX 27.2,
slim, epoch 7, ~20 min incl. XIP) and `xtool sdk install <darwin.xtoolsdk>` installs it; `xtool new` works;
`xtool dev build` compiles the template app (manifest, PIF, swift-build planning, all Swift/C compiles) and
**fails at the link**: the toolset's `ld64.lld` is the stock one from the Windows Swift toolchain, which
refuses iOS ("This version of lld does not support linking for platform iOS") and can't read Xcode 27 TBDs
(`unknown target arm64e.x1-ios`). Upstream's `darwin-tools-linux-llvm` ≥ 1.1.0 is a patched LLVM fixing both
(xtool-org/llvm-project, `swift/release/6.5.x` in 1.2.0) → the Windows toolset is now that LLVM built for
Windows (`Windows/build-darwin-tools.sh`, ~35 min on 8 cores with `-j 6`, 49 MB tarball, LLD 23.1.7). With it
**`xtool dev build` produces `HelloWin.app`** (`Mach-O 64-bit arm64 executable`, ad-hoc `_CodeSignature`) on
Windows, first by swapping the tools into the installed SDK, then end to end: `XTL_TOOLSET_TARBALL=…
XTL_OAM_TARBALL=… xtool sdk build` (10 min) → `sdk install` → `new HelloWin2` → `dev build` (1m44s) → Mach-O
arm64. Then `auth login`, `dev run` to the iPhone and `launch` (see "Install and launch on the device").
Next: `launch --debug`. Test project:
`%USERPROFILE%\xtool-sdk-debug\apps\HelloWin`.
`%USERPROFILE%\xtool-sdk-debug\xsr` holds the unpacked pkg/DDI used as a reference. Delete a partial SDK
output with `cmd /c rmdir /s /q "\\?\%USERPROFILE%\xtool-sdk-debug\sdk"`.

- unxip `WindowsDisk`: links whose target has `..` were never recognised as directory links (`\\?\` paths
  don't resolve `..`) → 78 file-symlinks to directories, unreadable; now normalised, and the fix-up pass
  repeats for link chains.
- unxip `WindowsDisk`: trailing `.`/space in a name (Xcode has `…/Metadata.generativefunctions/a-9DfMq….`)
  maps like the reserved characters; Win32 paths drop them, so Foundation couldn't touch those files.
- `SDKBuilder`: on Windows the slim copy uses `CopyFileExW` with `\\?\` paths; `FileManager.copyItem`
  fails past MAX_PATH (Xcode's `_Testing_CoreTransferable.swiftmodule/…` is 264 chars), even with
  `LongPathsEnabled=1`, as xtool.exe has no longPathAware manifest.
- Long paths, links and odd names everywhere SDK trees are handled: `XUtils/FileManager+WindowsLongPath.swift`
  (`longPath{ContentsOfDirectory,CreateDirectory,CopyFile,CopyItem,RemoveItem}`, Win32 on `\\?\` paths).
  `SDKBuilder`'s "Installing SDKs" walk and stage cleanup, `DarwinSDK` removal (temp bundle, `remove()`), and
  `FileManager.copyItem(at:to:preserveOwner:)` (used by `sdk install <.xtoolsdk>` and the Xcode.app copy) use
  them on Windows. Found in order: `createDirectory` past 248 chars (Win32 error 3); a directory link
  (`swift_static/clang -> ../clang/21`) that `CopyFileExW` can't make (error 5); file links, which
  `CopyFileExW` makes only with SeCreateSymbolicLinkPrivilege (error 1314; Developer Mode needs
  `SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE`); a leftover temp bundle holding the trailing-dot file that
  Foundation can't remove; and `copyItem(preserveOwner: false)` shelling out to `cp`, which on Windows is Git's
  (absent without Git; can't make a link before its target exists). Links are recreated with their (relative)
  target, as `copyItem`/`cp -R` do on Linux; this needs Developer Mode.
- `SwiftPMPIFDumper`: kept `SDKROOT` on Windows. Clearing it (against xcrun's on macOS) left the Windows
  toolchain without its standard library, so every manifest failed ("unable to load standard library for
  target 'x86_64-unknown-windows-msvc'").
- `BuildSessionManager`: on Windows swift-build's `swiftToolchainPath` is the install root holding
  `Toolchains\<v>` and `Platforms\<v>` (`%LOCALAPPDATA%\Programs\Swift`), not the toolchain ("missing required
  default toolchain"); and `SystemRoot` gets its Windows spelling back when an MSYS shell passed `SYSTEMROOT`:
  swift-build adds `SystemRoot` to tool environments, and TSC's environment block traps on the case-insensitive
  duplicate (`Fatal error: Duplicate values for key: 'ProcessEnvironmentKey(value: "SystemRoot")'`).

## iOS 17+ device services through swift-idevice (opt-in, 2026-12-08)

`XTL_IDEVICE=1 swift build …` (or `XTL_IDEVICE_PATH=<checkout>`) adds `../swift-idevice` as a path
dependency of XKit and defines `XTL_IDEVICE` there; without it the build is unchanged (verified: the
unflagged xtool.exe doesn't import swift_idevice.dll). Code is `#if XTL_IDEVICE`, not
`canImport(Idevice)`: a module left in the shared `.build` by an earlier flagged build makes `canImport`
true. XKit: `Sources/XKit/Debug/CoreDeviceSession.swift` (wraps `Idevice.Session`; throws `Unavailable`
in an unflagged build). `xtool launch` (additive): with the flag and a USB device it first tries the
CoreDevice tunnel (iOS 17+): mounts the DDI from the Darwin SDK if needed, launches through process control
(arguments passed on); if the tunnel can't open (iOS < 17) it falls back to the lockdown debugserver as
before. New `--debug [--debug-port N]`: launch suspended, serve debugserver on 127.0.0.1, print the lldb
commands, run until Ctrl-C. **Not run against a device yet.** Wi-Fi devices still take the old path.

- swift-idevice is now built like swift-rcodesign (own Rust crate, narrow C API); see its README and
  `docs/handoff.md`. On Windows it ships **`swift_idevice.dll`, which must sit next to xtool.exe**
  (copy it from `../swift-idevice/out/CIdeviceBinary.artifactbundle/x86_64-unknown-windows-msvc/`):
  two Rust staticlibs (it and swift-rcodesign) in one exe fail with duplicate std symbols.
- History: wrapping upstream's `idevice-ffi` directly clashed with libimobiledevice's libplist
  (header in one module, `plist_*` symbols at link); that design is gone.
- Device test 2026-12-09 (iPhone13,3, build 24B156, USB, Windows): `IdeviceSpike list` sees it;
  `--udid … info` opens the CoreDevice tunnel (RSD v7, 85 services); `mount` reports a DDI already
  mounted; `launch com.apple.Preferences` → pid. Then through `xtool launch` and `--debug`, below.
- **`xtool launch --debug` verified 2026-12-09** (same phone, iOS 27.2.1 per debugserver, USB, Windows, the
  Swift 6.4.3 toolchain's lldb): launched suspended, bridge on 127.0.0.1; lldb attached (stopped in
  `dyld\`_dyld_start`), a breakpoint on `ContentView.body.getter` hit at `ContentView.swift:5:9` with source,
  backtrace into SwiftUICore and `frame variable`; detach let the app run on. Windows lldb needs
  `platform select remote-ios` and `process connect -p gdb-remote …` (the host platform's own process plugin
  answers "remote connections are not supported"); the printed hints now say so (they work on any host).
  In `lldb -b` the attach after `process connect` never runs (sync mode waits for a stop event of pid 0);
  interactive or piped commands work. Slow: no on-disk shared cache (no "iOS DeviceSupport" on Windows), so
  libobjc etc. are read from device memory; the breakpoint took ~1–2 min to hit the first time.
- Speed, measured 2026-12-09 (time from `continue` to the breakpoint in `ContentView.body`): default
  106 s; `settings set target.memory-module-load-level partial` 8.5 s; `minimal` 8.5 s. Even the default
  only shows `SwiftUICore\`<redacted> + N` for system frames (names are stripped in memory), so `partial`
  loses only the offset; the printed hints now include it. Real system symbol names need the device's
  dyld shared cache (`com.apple.dt.remoteFetchSymbols` over RSD: `DSCFilePaths` request, one reply per file
  with `filePath` and `fileTransfer.expectedLength`, then file N on HTTP/2 stream 2(N+1); the `idevice`
  crate has the stream primitive, `iter_file_chunks`) plus something that lets lldb on Windows use it
  (it reads extracted dylibs via `platform select remote-ios --sysroot`; no DSC reading off macOS).
  pymobiledevice3 implements the fetch but is GPL-3.0: protocol only, no code.
- Not done: Wi-Fi (remote pairing) in xtool; `dev run --debug`; shared-cache symbols for lldb on Windows;
  Linux/macOS `.so`/`.dylib`; packaging the DLL with the Windows build.

## libimobiledevice strings (SwiftyMobileDevice, 2026-12-09)

`xtool devices` with an iPhone attached died with STATUS_HEAP_CORRUPTION (0xC0000374) in
`LockdownClient.deviceName()`: `CAPI.getString` wraps the malloc'd C string in
`String(bytesNoCopy:…, freeWhenDone: true)`, and Foundation on Windows releases that with `_aligned_free`.
`Windows/patches/SwiftyMobileDevice.patch` adds `CAPI.takeString` (Windows: copy, then `free`; elsewhere the
original call) and uses it there and in `InstallationProxyClient`'s error. `Data(bytesNoCopy:…,
deallocator: .free)` is fine. Verified: `xtool devices` lists the phone.
- Also fixed for `XTL_CI=1`: `BuildSessionManager`'s Windows `setenv` used the deprecated `getenv`.

## Install and launch on the device (2026-12-09)

End to end on Windows with an iPhone 12 Pro (iOS build 24B156) over USB and a free Apple ID:
`auth login` (password + 2FA) → `dev run -u <udid>` (build, provisioning incl. revoking two old certificates
at the user's OK, signing, packaging, upload, install, verify; exit 0) → after the user trusted the
developer on the phone, `launch -u <udid> --usb XTL-<team>.com.example.HelloWin2` (exit 0; the user
confirmed the app opened on the phone). As on Linux,
`dev run` doesn't launch on a device, and the installed bundle ID carries xtool's `XTL-<team>.` prefix
(`ProvisioningIdentifiers`), so `launch com.example.HelloWin2` fails with "expected integer PID".

Fixes on the way:
- `ProcessZIPCompressor` (upstream TODO for Windows): no zip/unzip on Windows → the system's bsdtar
  (`%SystemRoot%\System32\tar.exe`; Git's GNU tar reads `C:` as a host): `--format zip --options
  zip:compression=store` (= `zip -0`, links kept like `-y`) and `-x -f … -C` (creates the directory first).
  `-a` doesn't know `.ipa`, hence `--format`. Entries get mode 0666 (no x bit); installd accepted the app.
- SwiftyMobileDevice: device paths went through `URL.withUnsafeFileSystemRepresentation`, which on Windows
  yields `\PublicStaging`. New `URL.withDevicePath` (Windows: `path`, POSIX; elsewhere unchanged) in AFC,
  installation_proxy, mobile_image_mounter and debugserver (in `Windows/patches/SwiftyMobileDevice.patch`).
- libimobiledevice from vcpkg (MSVC): `include/endianness.h` compares `le64toh` against `__LITTLE_ENDIAN`
  but the 16/32-bit macros against `__BIG_ENDIAN`; MSVC defines no `__BYTE_ORDER`, so every 64-bit field
  was byte-swapped. AFC headers are 64-bit LE → the device closed the connection (`recv returned 0`,
  `AFC_E_MUX_ERROR`, shown by xtool as `muxError` after "Connecting 100%"). Overlay port
  `Windows/vcpkg-ports/libimobiledevice` adds `-D__LITTLE_ENDIAN__` on WIN32. Isolated with a C test on the
  vcpkg libraries and cross-checked with the Rust `idevice` crate (AFC fine over the same AMDS).
  Worth reporting to vcpkg/libimobiledevice (not done: user's decision).

Open:
- `auth login` printed "Logged in." and saved the token, but the process didn't exit (left running until
  killed). Not investigated; suspect an event loop/thread (NIO, anisette WebSocket) kept alive on Windows.
- First `auth login` attempt: GSA answered HTTP 503 on the re-auth after 2FA; a retry minutes later worked
  without asking for a code (Apple-side, same code path on every platform).
- Processes xtool or the agent start get a hidden console here; to log in, the user ran it themselves.

## Resource compilers: actool, ibtool, momc (2026-12-09)

Xcode's `actool` (asset catalogs), `ibtool` (storyboards/XIBs) and `momc` (Core Data models) are closed
and macOS-only. SweetPad (sweetpad-dev/sweetpad, MIT OR Apache-2.0, Rust) has reimplementations that
speak Xcode's command lines. They are built standalone in
`%USERPROFILE%\projects\research\resource-tools`: one binary, dispatched by its name, copied as
`actool.exe`, `ibtool.exe` and `momc.exe` into `<SDK>/toolset/bin` (provenance and steps in its README).
The SweetPad code is unchanged except `localtime_s` in momc and a minimal `sweetpad-lib` without its
Unix-only modules. xtool's code is unchanged: swift-build finds the tools by name on its executable search
path (`toolset/bin` via `__XCODE_BUILT_PRODUCTS_DIR_PATHS`), as it would on Linux.

On Windows swift-build needed fixes for that (`Windows/patches/swift-build.patch`):
- `__XCODE_BUILT_PRODUCTS_DIR_PATHS` was split at `:`, so `C:/…/toolset/bin` fell apart and nothing was
  found there (also why `actool` was looked up as `<project>\actool`). Now `Path.pathEnvironmentSeparator`.
- `StackedSearchPath.lookup("actool")` doesn't find `actool.exe`: it tries `<name>.exe` too, for names
  without an extension.
- `discoveredIbtoolToolInfo` reads the key `com.apple.<basename>.version`; with `actool.exe` that was
  `com.apple.actool.exe.version` ("The data is missing"). The `.exe` is dropped.
- `momc`'s generated-file discovery calls `prependingPrivatePrefixIfNeeded` (macOS `/private` symlinks),
  whose `AbsolutePath("/private")!` traps on Windows. Identity there.
- Found on the way, not resource-specific: the Touch task (`cmd /c copy /b <abs path> +,,`) touches a file
  only when the working directory is its own; from elsewhere it writes a copy into the working directory
  (the project root), and for a directory, a bundle here, it copies every file in it there, flat, with
  the original times. That is where the stray `Info.plist`, `PkgInfo`, the app binary and `Assets.car` in
  the project roots after clean builds came from (also in HelloWin/HelloWin2 from earlier builds). Found by
  putting directories with those names in the project root: Touch failed with "Access is denied".
  Now `powershell -NoProfile -NonInteractive -EncodedCommand` with
  `Get-Item -LiteralPath … | LastWriteTime = Get-Date` (`touch -c` for files and directories; encoded,
  so no path needs quoting).

Verified (build only, clean and incremental), `%USERPROFILE%\xtool-sdk-debug\apps`:
- HelloAssets: a color set → `Assets.car` in the package's resource bundle.
- HelloResources: color set + `Main.storyboard` + `Model.xcdatamodeld` (entity `Note`, class codegen) →
  `Assets.car`, `Main.storyboardc` (`Info.plist`, two nibs), `Model.momd` (`Model.mom`,
  `VersionInfo.plist`), and the Swift that momc generated for `Note` compiles. Its `ContentView` loads all
  three (`Color("Accent", bundle: .module)`, `UIStoryboard(name: "Main", bundle: .module)`, an in-memory
  `NSPersistentContainer` inserting a `Note`) for the on-device check, not done yet.

Also from SweetPad, same binary: `mapc` (Core Data mapping models) and `xcstringstool` (String Catalogs,
`.xcstrings`; PetNote-oss needs it).

How close SweetPad's output is to Xcode's is not measured here. The alternative, if it falls short, is
nomac (Apache-2.0, Swift, with a clean-room statement), which reports its own output as identical to
Xcode's for 54/99 catalogs, 457/588 storyboards and 11/11 Core Data models.

## Real Xcode projects (2026-12-09)

Downloaded open-source apps (`%USERPROFILE%\xtool-sdk-debug\apps`), built with `xtool dev build` from the
`.xcodeproj` (xtool 2.x converts it to a PIF itself):

- **sindresorhus/Blear** (MIT; app + Action Extension, two asset catalogs, package `Defaults`, a SwiftLint
  script phase). Fixed on the way:
  - XcodeProj fork (`Windows/patches/XcodeProj.patch`), **not Windows-specific**: Xcode 26 writes
    `dstSubfolder = PlugIns;` instead of `dstSubfolderSpec = 13;`; `XCProjEncoder` read only the latter, so the
    copy phase became "absolute" and the extension was embedded at `/Action Extension.appex` (an assertion
    here; on Linux a copy to the file system root). Now the named form maps to the same `SubFolder`; names
    with no numeric equivalent (`Product`, `None`, `Other`, unknown) are rejected instead of guessed.
  - swift-build: the script file is `Script-<originalObjectID>.sh`, and xtool's generated phase IDs look like
    `<target>::PHASE:0`; `:` is not allowed in Windows file names ("Invalid argument (22)"). Windows maps
    `<>:"/\|?*` to `_` in that file name only.
  - swift-build: script phases run `/bin/sh -c <script>`; there is no `/bin/sh` on Windows. Now `sh.exe` from
    PATH, else `%ProgramFiles%\Git\usr\bin\sh.exe` (Git for Windows), with the script path in `/` form (sh
    reads `\` as an escape); `/bin/sh` as before when neither exists.
  - **Blocked** by the Swift 6.4.3 Windows toolchain (`+Asserts`): swift-frontend asserts in SILGen
    (`!E->getType()->hasLValueType() && "l-values must be emitted with emitLValue"`, SILGenExpr.cpp:7606) on
    `Defaults.swift:314`, a parameter-pack closure (`(repeat self[each keys])`). A compiler bug, not the port;
    a toolchain without assertions, or a newer one, is the way round.
- **XunMengWinter/PetNote-oss** (MIT; SwiftUI app + widget, Alamofire, Nuke, Mantis, a String Catalog):
  **builds** (`xtool/mymx.app`, 23 MB: widget in `PlugIns`, `Assets.car`, en/ja/zh-Hans/zh-Hant strings,
  Alamofire/Mantis bundles). Fixed on the way:
  - `xcstringstool` from SweetPad (see above); swift-build ran its `--dry-run` with the bare name from the
    xcspec, resolved against the working directory. `XCStringsCompiler` now resolves `commandLine[0]` on the
    executable search paths, as its own `generate-symbols` path already did (all platforms; Linux had the
    same failure).
  - CopyStringsFile: encoding detection exists only `#if canImport(Darwin)` (NSString), so every `.strings`
    without `--inputencoding` failed ("could not detect encoding"; Linux too). Windows branch: UTF-32/UTF-16
    byte-order marks, else valid UTF-8.
  - The Windows toolchain is `+Asserts`, and two of its self-checks abort on valid code: debug-type
    round-tripping (Mantis: `Failed to reconstruct type … sil_box_type { var CGFloat }`, IRGenDebugInfo) and
    TBD-vs-IR validation (PetNote: dynamic-replacement symbols of property wrappers). xtool adds
    `-Xfrontend -disable-round-trip-debug-types -Xfrontend -validate-tbd-against-ir=none` for Darwin targets on
    a Windows host (`BuildCoordinator`); text-based stubs are off anyway.
  - Planning took ≈15 min the first time with the Debug build of xtool (swift-build's
    `BuildDescription.construct`, checked with lldb: progressing, not stuck); later builds plan in seconds.
    The user wants the Debug build while debugging.
  - **Installed on the iPhone** with `dev run` (app + widget, free account), after two more fixes:
    - Provisioning first failed with "An Application Group with Identifier
      'group.XTL-<team>.pet.zzz.loveoss' is not available"; the retry found the group and went on (it had
      been created; Apple-side or a lost response, same code on every platform; not investigated further).
    - installd rejected the widget: "A valid provisioning profile for this executable was not found"
      (0xe8008015). Its profile was right, but its signature still carried the build's entitlements
      (`group.pet.zzz.loveoss`, no `application-identifier`). xtool scopes entitlements by bundle path
      (`PlugIns/PetWidgetExtension.appex`); apple-bundles names nested bundles by their file-system relative
      path, `PlugIns\PetWidgetExtension.appex` on Windows, so the scope never matched. swift-rcodesign's FFI
      (`entitlement_scope`, `Windows/patches/swift-rcodesign.patch`) now spells scopes with `\` on Windows;
      rebuild with `Windows/build-rcodesign.sh`. Checked by `dev build --sign` + reading the widget's
      signature entitlements, then installed.
    Any app with an extension (widget, share/action extension) was affected; HelloWin2 had none.
    The user opened PetNote on the phone: it works (2026-12-09).
- **Ice Cubes** (Dimillian/IceCubesApp @98098b9, AGPL-3.0; Mastodon client): 13 local packages, 12
  remote ones, app + 4 extensions (action, widgets, notifications, share), SwiftData, String Catalogs.
  **Builds** (`dev build`, Release xtool, 3.5 min once dependencies and SDK modules were cached;
  `Ice Cubes.app` 230 MB) with no change to its sources; only `IceCubesApp.xcconfig` from its template,
  as its README asks. **Installed** with `dev run` (app + 4 extensions, free account). What it took:
  - Provisioning failed again on the first run with "An Application Group with Identifier
    'group.XTL-<team>.com.example.IceCubesApp' is not available", and passed on the retry. Twice out of
    two new groups (PetNote too), so it looks like xtool assigning a group right after creating it, before
    Apple's side has it; not Windows-specific, not investigated yet.
  - Dependency checkouts: first worked around by hand, now automatic
    (`XToolSupport/WindowsPackageCheckouts.swift`, called by `SwiftPMPIFDumper` on Windows). A fresh clone
    of Ice Cubes builds with no manual step (5.5 min from nothing, 2026-12-10):
    - SwiftPM runs with `GIT_CONFIG_*` `core.longpaths=true` and `core.symlinks=false` (appended to any
      inherited `GIT_CONFIG_COUNT`; nothing global changes).
    - Symlinks (RevenueCat: `CustomEntitlementComputation` → `Sources`, `LocalReceiptParsing`): with symlinks
      off git writes each as a text file and SwiftPM finds no sources. Each stub is replaced by a junction
      to the directory (no privilege needed; a copy if `mklink /J` fails) or a copy of the file, then
      `--skip-worktree`. The target is read from the git object, not the stub, and must stay inside the
      checkout. git can leave stubs read-only; the attribute is cleared first.
    - Paths Windows can't hold (Bodega: `docs/.../!=(_:_:).json`; also `<>:"|?*`, control characters,
      trailing dot/space, reserved device names, `.git`/`git~N` spellings): git won't check out such a
      commit. The checkout is made again from SwiftPM's repository cache, sparsely without exactly those
      paths (`core.protectNTFS=false` only for that checkout: the paths it would refuse are never written),
      and recorded in `.build/workspace-state.json`, replacing the partial entry SwiftPM leaves, so SwiftPM
      keeps it. An existing sparse checkout at the pinned revision is reused.
    - `dump-pif` runs once; on failure, if the repair changed something, once more. SwiftPM's first error
      (`Couldn't check out revision ...`) still shows in the output even when the retry succeeds.
    - Foundation spells Windows paths `/C:/...` and directory URLs with a trailing `/`; both are stripped
      before paths go to `mklink` or are compared.
    - A shell left inside a checkout makes SwiftPM fail to replace it (Win32 error 32).
  - SwiftData macros: OpenAppleMacros had none. Written (local branch `swiftdata-macros` of
    `../OpenAppleMacros`, not published): `@Model`, `@_PersistedProperty`,
    `@_TransformablePersistedProperty`, `@Attribute`, `@Relationship`, `@Transient`, `@ModelActor`, and
    `@Query`, which this SDK (Xcode 27) declares as a macro in `_SwiftData_SwiftUI`, no longer a property
    wrapper. Clean-room from the `.swiftinterface` contracts; fixtures in `IntegrationTests/SwiftData`
    type-check against the iOS SDK, but comparing with Apple's expansions needs `run.sh` on a Mac.
    Not yet: `#Unique`, `#Index`, model subclassing.
  - `#Predicate`/`#Expression`: the Windows toolchain's own FoundationMacros is built for
    swift-corelibs and expands to `FoundationEssentials.Predicate`; the iOS SDK has `Foundation.Predicate`.
    The same swift-foundation sources (Apache-2.0, e190e15, unmodified) are now built into
    OpenAppleMacrosServer with `FOUNDATION_FRAMEWORK` + `FOUNDATION_SINGLE_MODULE`, as Apple's
    Foundation does, plus a `FoundationMacros` plugin stub so swiftc asks our server first. Probably
    the same on Linux.
  - The toolchain's AST verifier (asserts only) aborted on a `ForEach($items) { $item in ... }` closure
    ("LocalDiscriminator is set multiple times"): `-Xfrontend -disable-ast-verifier`
    (`BuildCoordinator`, Windows), which is what compilers without assertions, Xcode's included, do anyway.
  - Installed by hand into the SDK until there's an OAM release: the new `OpenAppleMacrosServer.exe`
    (v1.4.1 kept as `~/.config/xtool/OpenAppleMacrosServer-v1.4.1.exe.bak`) and empty
    `toolset/plugins/{SwiftDataMacros,FoundationMacros}.dll`.

## Build speed (2026-12-09)

Test machine: i3-1315U (2 performance + 4 efficiency cores, 8 threads), 16 GB, NVMe; a Mac with Apple
silicon compiles several times faster, so absolute times here are not comparable to Xcode's.
- xtool itself: use a Release build (`swift build -c release`); the Debug build plans a fresh project for
  ~15 minutes (PetNote), mostly in unoptimized swift-build.
- `BuildCoordinator` (Windows only): SDK modules go to one shared cache,
  `%LOCALAPPDATA%\xtool\SDKExplicitPrecompiledModules` (`SDK_EXPLICIT_MODULES_OUTPUT_PATH`), instead of
  every project's DerivedData, like Xcode's global DerivedData; and `COMPILER_INDEX_STORE_ENABLE=NO`, since
  nothing reads the index store (`XTL_INDEX_STORE=1` keeps it).
- Windows Defender exclusions for the SDK, the build folders and swift-frontend/clang/xtool (user's
  machine setting, not part of xtool).

## kxbuild's open examples (2026-12-10)

The examples and templates of kxbuild (github.com/kxbuild, Apache-2.0, a commercial iOS-on-Windows tool)
used as a test set. Native ones all build with `xtool dev build`:
- `swift-gallery` (SwiftUI) 28 s, `objc-gallery` (UIKit, Objective-C) 20 s: as they are.
- `kxbuild-app-templates` project templates (placeholders `__NAME__`, `__BUNDLE_ID__`, ... filled in by a
  script): SwiftUI, UIKit Swift, UIKit Objective-C, Objective-C + Swift, WKWebView: as they are.
  Swift framework and Objective-C static library: failed with "Expected one application target"; xtool now
  builds a project without an app the way Xcode does (all targets, products copied to `xtool/`, nothing to
  sign or run). Not Windows-specific; a candidate for a separate upstream PR.
- The 27 extension templates (25 app extensions, 2 ExtensionKit) as xtool projects: SwiftPM package with a
  host app and the extension, `xtool.yml` `extensions:` (generated by a script; kxbuild instead adds a
  target to an `.xcodeproj`, an editor feature kept out of xtool). All build. Fixed on the way:
  - `xtool.yml` `resources:` were copied verbatim, so an `.xcassets` landed as a folder iOS ignores. Asset
    catalogs, storyboards, xibs and string catalogs now go through Copy Bundle Resources and are compiled.
  - ExtensionKit extensions (`EXAppExtensionAttributes` in their Info.plist: App Intents, Background Assets)
    were built as Foundation extensions in `PlugIns/`. Now product type `extensionkit-extension`, embedded
    in `Extensions/`, attribute generation off (needs `exutil`, not in the SDK; the Info.plist has them).
  - No `Assets.car` for the widget template: not a bug. Its AccentColor / WidgetBackground color sets have
    no color value (`{"idiom": "universal"}` only), so there is nothing to compile; with an image the car
    is written.
  - Not covered: App Clips (no `xtool.yml` notion), build settings per extension (kxbuild's templates set
    e.g. `ASSETCATALOG_COMPILER_WIDGET_BACKGROUND_COLOR_NAME`), signing of each type (a free account can't
    sign Network Extension, Family Controls, credential provider, App Clip).
- Not native, not done yet (CocoaPods and React Native since: see below): Flutter, Kotlin Multiplatform (need their own
  tool to generate the Xcode project / Pods, then xtool builds it); .NET MAUI (built by `dotnet`), Unity and
  Godot (export an Xcode project from their editor first), Expo.

## CocoaPods and React Native (2026-12-10)

CocoaPods runs on Windows (RubyInstaller 3.4 + `gem install cocoapods`, MSYS2's libcurl via
`pacman -S mingw-w64-ucrt-x86_64-curl`) with `Windows/cocoapods/xtool_cocoapods_windows.rb` loaded
first: `set RUBYOPT=-rC:/path/to/xtool/Windows/cocoapods/xtool_cocoapods_windows.rb`. Then
`pod install` as usual and `xtool dev build` next to the `.xcworkspace` (with an `xtool.yml` of
`version: 1`). What the shim fixes:

- The cache lock (deleted while open; Windows can't) and the cache copy (`rsync`; Windows has none).
- Generated embed scripts: `/usr/bin/codesign` → `codesign` (xtool's, on the script PATH), `rev` → `awk`.
  xtool emulates `rsync` for these scripts (`EmulatedTools+Rsync.swift`) and skips static archives in
  `codesign`.
- `xcodebuild -version`: answered from the SDK's iPhoneOS platform version.
- `curl -o /dev/null -w '%{http_code}'` through cmd.exe (quotes kept, no /dev/null): React Native's
  check for the prebuilt Hermes returned `'200'` and fell back to building Hermes from source.
- `node -p require.resolve(...)` paths `C:\...` spliced into JavaScript strings: given as `C:/...`.
- Ruby's `Dir.glob` and `Dir.children` fail past 260 characters even with long paths enabled and a
  long-path-aware ruby.exe. Pod file lists use Find and a glob fallback; React Native's prebuilt
  `ReactNativeDependencies.xcframework` still nests too deep, so on Windows build those from source:
  `set RCT_USE_RN_DEP=0` (folly, glog, boost, ... from their podspecs).
- Pod prepare scripts (glog's `configure`): `Windows/cocoapods/bin` has `xcrun` (`-find`,
  `--show-sdk-path`, run), `xtool-ios-cc` (the Swift toolchain's clang with `-target arm64-apple-ios`
  and `ld64.lld` from the SDK) and `ld`; the shim puts it first on PATH.
- Tarball pods (hermes-engine) with framework symlinks: Windows' bsdtar, which creates real symlinks;
  Git's MSYS tar can't link to a file later in the archive.
- `command -v TOOL` (a shell builtin; React Native looks for ccache): `where TOOL`.
- Headers in `Pods/Headers` are symbolic links (as on macOS), not CocoaPods' Windows hard links: clang
  sees a hard link as a different file, so a header reached as `"X.h"` and `<Pod/X.h>` was `#import`ed
  twice ("duplicate interface definition", SocketRocket). Symlinks need Developer Mode; without it the
  shim warns and keeps hard links.
- Relative paths that end up in shell script phases: Ruby's `Pathname#relative_path_from` and Node's
  `path.relative` (preloaded `node-posix-relative.js` for node run by CocoaPods) give `/`, not
  `..\node_modules\react-native` (sh eats the backslashes).
- `ios/.xcode.env(.local)`: React Native writes them with `system("echo '...' > FILE")`, which cmd.exe
  turns into a quoted CRLF line; the shim writes them. The `.local` file (per machine, not committed)
  also puts `Windows/cocoapods/bin` on the build scripts' PATH (`ipconfig getifaddr` for the Metro IP
  in `ip.txt`) and sets `CONFIG_CMD`, since bundle.js runs the default `'node' 'cli.js' config`
  through cmd.exe, where single quotes don't quote.
- `HERMES_CLI_PATH`: the hermes-compiler package's `win64-bin/hermesc.exe` instead of `osx-bin`.
- `[CP] Copy Pods Resources`: `C:\...` resource paths count as absolute.

XcodeProj didn't know the `Project` header attribute CocoaPods writes (the default visibility); it is
accepted now (in `Windows/patches/XcodeProj.patch`). swift-build's clang dependency scan wrote the same
module file from concurrent tasks, which fails on Windows (`register(path:)` retries and accepts a file
another task wrote; in `Windows/patches/swift-build.patch`).

React Native 0.88 (`react-native-gallery`): `npm ci`, `pod install` (86 pods) and `xtool dev build`
complete on Windows: `RNGallery.app` is an arm64 executable with `React.framework`,
`hermesvm.framework`, the Hermes-bytecode `main.jsbundle` (3.2 MB), assets and `ip.txt`. Not run on
the device yet.

## Unit tests (2026-12-10)

At the time of this log, `swift build --build-tests $XTOOL_WIN_FLAGS` (debug; release isn't built for testing) and
`swift test --skip-build $XTOOL_WIN_FLAGS` ran 152 tests in 24 suites; `validateXcode` cancels
without `XTL_TEST_XCODE_APP`, as on Linux. Bugs the tests found on Windows, fixed in the sources:

- The UCRT's invalid-parameter handler terminates the process on `_write(-1)` / `_get_osfhandle(-1)`.
  `withCRTInvalidParametersAsErrors` (`XUtils/System+Utils.swift`) sets a no-op per-thread handler
  around those calls, so a closed descriptor is `EBADF`, as on POSIX.
- `BSPCommandTransport` (`xtool dev build-server`) hung on exit: on Windows `JSONRPCConnection.close()`
  waits for its read loop, which only returns on EOF of the input pipe. `BSPCommandTransport.close()`
  closes the pipe's write end first; every close goes through it.
- Synchronized folders: Windows' FileManager doesn't treat dot files as hidden; they're filtered
  like Xcode does.
- `C:/...` file references: xcode-project-format and XcodeProj only knew `/` and `~` as absolute
  (`Windows/patches/xcode-project-format.patch`, `XcodeProj.patch`).

Tests that need POSIX descriptors (nonblocking flags, `fcntl`) are `#if !os(Windows)`; pipe tests get
a CRT descriptor from a duplicated pipe `HANDLE`.

## Entitlements, Ctrl+C, Wi-Fi (2026-12-10)

- Entitlements that only need their capability on the App ID weren't recognized, so a paid team's
  profile lacked them and the install failed: Network Extension (its value is a list of provider
  types, e.g. `packet-tunnel-provider`; was a Bool and commented out), Personal VPN
  (`com.apple.developer.networking.vpn.api`), Associated Domains, iCloud, Game Center, Apple Pay,
  Wallet, Data Protection, Wi-Fi info, Hotspot, AutoFill, ClassKit, ... (`EntitlementTypes+Capabilities.swift`,
  values kept as declared). iCloud containers and merchant IDs still have to be assigned in the portal.
- Ctrl+C: Windows has no signal sources; `SIGINT` was ignored, so only the build's children died and
  xtool printed "Build failed". A console control handler cancels now (a second Ctrl+C ends the process).
- Build scripts run by Git's `sh.exe`. Started from cmd or PowerShell its PATH is the Windows one,
  without grep/sed/cut (React Native's `grep -q DEBUG=1` failed, so every build switched the prebuilt
  React to Release and back). The script command puts `/usr/bin` first, as Git Bash does.
- React Native's prebuilt switch spawns `tar`: Git's reads `C:` as a host. `.xcode.env.local` puts a
  copy of Windows' tar first on the scripts' PATH (`%LOCALAPPDATA%\xtool\windows-tar`).
- The bundle needs swift-build's resource bundles (`SwiftBuild_*.bundle`) next to xtool.exe.
- Wi-Fi: `xtool pair` makes a remote pairing over USB (the device shows a PIN), saved under the
  persistent directory; `xtool launch` / `dev run --launch/--debug` then open the CoreDevice tunnel
  over the network (`_remotepairing._tcp` at the address usbmuxd reports for Wi-Fi sync).

## Flutter (2026-12-11)

Flutter's iOS Runner project drives Dart through `xcode_backend.sh` (a macOS script). `xtool dev build`
redirects its build phases to `xtool flutter-backend`, which runs the host-independent parts itself.

- **Setup**: `flutter pub get` in the project first (writes `ios/Flutter/Generated.xcconfig`). Then
  `xtool dev build` next to `ios/Runner.xcodeproj` with an `xtool.yml`.
- **Debug**: `flutter build bundle --debug` makes the Dart kernel + assets (cross-platform); App.framework
  gets those plus a stub binary (the kernel runs under the JIT engine). Flutter.framework from the `ios`
  engine artifact. Works on Windows.
- **Release / profile**: the Dart kernel is AOT-compiled. `flutter-backend` runs `gen_snapshot` on
  `kernel_blob.bin` (`--snapshot_kind=app-aot-assembly`), assembles the output into App.framework/App with
  clang (`-target arm64-apple-ios`), drops the kernel, and uses the `ios-release` / `ios-profile` engine.
- **`gen_snapshot`**: Flutter ships it for iOS only on macOS. On Windows set `XTOOL_GEN_SNAPSHOT` to a
  cross-host `gen_snapshot` (a file, or a directory with `release/` and `profile/` subdirs) built from the
  Dart SDK and **matching the engine revision** (`<flutter>/bin/internal/engine.version`) — a mismatch gives
  "Wrong snapshot version" at launch. Prebuilt per Flutter release:
  [xcross-compilers](https://github.com/Abdelrahman1atef/xcross-compilers) (CI-verified byte-identical to
  Apple's macOS compiler on the `flutter create` app; verify the `App.framework/App` hash against its
  `manifest.json` to self-check). It is a third-party binary that compiles your Dart, so verify before use.
- **State**: debug built; release/profile wired and compiling; the AOT run on the device is still to do.

## Decisions

- xtool 2.x (`pre/2.x`), not 1.x: superset of `main`, what will ship.
- Linux HTTP stack (NIO) on Windows, not URLSession: only way to keep every Linux behaviour.
- Nothing disabled: unxip and CombineSchedulers were briefly gated off, then ported instead.
- Publishing (open source): not done; needs the user's choice of name, GitHub account, and how to handle
  commit e-mails (use a GitHub noreply address in public history).
