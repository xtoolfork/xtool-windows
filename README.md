# xtool-windows

**Русский** · [English](#english)

Нативный порт и дистрибутив **[xtool-org/xtool](https://github.com/xtool-org/xtool)** 2.x для Windows 10/11 x64. Собирайте, подписывайте, запускайте и отлаживайте приложения для iOS на Windows — без WSL и Mac. Для запуска и отладки нужен физический iPhone или iPad; симулятор iOS доступен только на macOS.

> [!IMPORTANT]
> Порт основан на экспериментальной архитектуре xtool 2.x. Проект активно развивается; совместимость отдельных функций зависит от версии iOS, Xcode SDK и внешних инструментов.

## Возможности

- Сборка SwiftPM-пакетов, проектов Xcode (`.xcodeproj`) и рабочих областей (`.xcworkspace`) в приложения для iOS ARM64.
- Ресурсы и расширения: asset catalogs, storyboards, XIB, Core Data, String Catalogs, виджеты и другие расширения; для сборки соответствующих ресурсов в дистрибутиве должны быть инструменты SDK.
- Подпись и provisioning через Apple ID (`xtool auth`) и `rcodesign`.
- Установка, запуск, логи и отчёты о сбоях на подключённом устройстве; USB и Wi-Fi-сопряжение (`xtool pair`).
- Отладка через LLDB и VS Code (`xtool dev run --debug`, `xtool dev vscode`), тесты XCTest/XCUITest и повторная сборка с перезапуском (`--live`).
- Загрузка подписанной сборки в App Store Connect (`xtool dev upload`) при наличии платной команды и API-ключа.
- Поддержка CocoaPods, React Native и Flutter; для ряда сценариев требуются дополнительные инструменты и настройки.

## Быстрая установка (одной командой)

Откройте PowerShell и выполните:

```powershell
irm https://raw.githubusercontent.com/unkwnunkw0/xtool-windows/windows-2.x/Windows/install.ps1 | iex
```

Скрипт сам проверит и доустановит зависимости через `winget` (Swift 6.4+, VS C++ Build Tools, Git for Windows, Apple Devices), включит Developer Mode и Long Paths, скачает свежий `xtool-windows-x64.zip` с проверкой SHA-256, пропишет `xtool` (и алиас `xtoolw`) в `PATH`, зарегистрирует **xtool for Windows** в «Установленных приложениях» Windows (с чистым удалением через `uninstall.ps1`) и запустит `xtool doctor`. После этого скачайте `Xcode.xip` из [Apple Developer Downloads](https://developer.apple.com/download/all/) и выполните `xtool setup`.

### Ручная установка из ZIP

1. Установите Swift for Windows 6.4+, Visual Studio C++ Build Tools с Windows SDK, Git for Windows и Apple Devices из Microsoft Store либо iTunes. Включите Developer Mode и поддержку длинных путей.
2. Скачайте `xtool-windows-x64.zip` и `xtool-windows-x64.zip.sha256` со [страницы релизов](https://github.com/unkwnunkw0/xtool-windows/releases).
3. Проверьте SHA-256, распакуйте ZIP и добавьте папку `bin` в `PATH`.
4. Скачайте `Xcode.xip` из [Apple Developer Downloads](https://developer.apple.com/download/all/), затем выполните:

```powershell
Get-FileHash .\xtool-windows-x64.zip -Algorithm SHA256
xtool doctor
xtool setup
```

`xtool doctor` показывает обнаруженные проблемы и подсказки. `xtool setup` настраивает Apple ID и SDK из загруженного `Xcode.xip`. Соблюдайте условия Apple для загрузки и использования Xcode.

## Первое приложение

Подключите и разблокируйте устройство, подтвердите доверие этому компьютеру, затем:

```powershell
xtool new HelloApp
Set-Location HelloApp
xtool dev run --launch
```

Для настройки отладки в VS Code:

```powershell
xtool dev build
xtool dev vscode
```

Список команд: `xtool --help`. Состояние автоматических проверок видно во вкладке [Actions](https://github.com/unkwnunkw0/xtool-windows/actions).

## Сборка из исходников

Нужны Swift 6.4.3 или новее, Visual Studio C++ Build Tools с Windows SDK и Git for Windows (Rust/Cargo не требуется — готовые бинарники `rcodesign` и `swift-idevice` скачиваются автоматически). Bootstrap устанавливает зафиксированные vcpkg-зависимости; пропатченные Swift-зависимости подтягиваются автоматически из форков, указанных в `Package.swift`.

```powershell
git clone --branch windows-2.x https://github.com/unkwnunkw0/xtool-windows.git
Set-Location xtool-windows
. .\Windows\bootstrap.ps1
swift build -c release @XToolWinFlags
```

Точку перед путём оставьте: она загружает переменные окружения в текущий PowerShell. Если Developer Mode и длинные пути ещё не включены, запустите PowerShell от администратора и используйте `. .\Windows\bootstrap.ps1 -ConfigureWindows`. Для сборки и запуска тестов используйте `./Windows/build.ps1`. Локальная упаковка Release-сборки (`./Windows/package.ps1`) требует архивы SDK в `Windows/out/`.

---

## English

Native Windows port and distribution of **[xtool-org/xtool](https://github.com/xtool-org/xtool)** 2.x for Windows 10/11 x64. Build, sign, run, and debug iOS apps on Windows without WSL or a Mac. A physical iPhone or iPad is required to run and debug apps; the iOS Simulator requires macOS.

> [!IMPORTANT]
> This port follows the experimental xtool 2.x architecture and is under active development. Feature compatibility depends on the iOS and Xcode SDK versions and external tools.

## Features

- Build SwiftPM packages, Xcode projects (`.xcodeproj`), and workspaces (`.xcworkspace`) into ARM64 iOS apps.
- Build resources and extensions: asset catalogs, storyboards, XIBs, Core Data, String Catalogs, widgets, and other extensions. The matching SDK resource tools must be present in the distribution to compile these resources.
- Sign and provision apps with an Apple ID (`xtool auth`) and `rcodesign`.
- Install and launch apps, stream logs, retrieve crash reports, and pair with devices over USB or Wi-Fi (`xtool pair`).
- Debug with LLDB and VS Code (`xtool dev run --debug`, `xtool dev vscode`), run XCTest/XCUITest, and rebuild/relaunch on changes (`--live`).
- Upload signed builds to App Store Connect (`xtool dev upload`) with a paid team and API key.
- CocoaPods, React Native, and Flutter support; some workflows require additional tools and configuration.

## Quick install (one command)

Open PowerShell and run:

```powershell
irm https://raw.githubusercontent.com/unkwnunkw0/xtool-windows/windows-2.x/Windows/install.ps1 | iex
```

The installer checks and installs missing prerequisites via `winget` (Swift 6.4+, VS C++ Build Tools, Git for Windows, Apple Devices), enables Developer Mode and Long Paths, downloads and SHA-256-verifies the latest `xtool-windows-x64.zip`, adds `xtool` (and `xtoolw`) to your `PATH`, registers **xtool for Windows** in Windows Installed Apps (with `uninstall.ps1`), and runs `xtool doctor`. Then download `Xcode.xip` from [Apple Developer Downloads](https://developer.apple.com/download/all/) and run `xtool setup`.

### Manual ZIP install

1. Install Swift for Windows 6.4+, Visual Studio C++ Build Tools with the Windows SDK, Git for Windows, and Apple Devices from the Microsoft Store or iTunes. Enable Developer Mode and long paths.
2. Download `xtool-windows-x64.zip` and `xtool-windows-x64.zip.sha256` from the [releases page](https://github.com/unkwnunkw0/xtool-windows/releases).
3. Verify the SHA-256, extract the ZIP, and add its `bin` directory to `PATH`.
4. Download `Xcode.xip` from [Apple Developer Downloads](https://developer.apple.com/download/all/) and run:

```powershell
Get-FileHash .\xtool-windows-x64.zip -Algorithm SHA256
xtool doctor
xtool setup
```

`xtool doctor` reports missing components and suggestions. `xtool setup` configures Apple ID access and installs the SDK from the downloaded `Xcode.xip`. Follow Apple's terms for downloading and using Xcode.

## Build your first app

Connect and unlock your device, trust this computer, then run:

```powershell
xtool new HelloApp
Set-Location HelloApp
xtool dev run --launch
```

To configure VS Code debugging:

```powershell
xtool dev build
xtool dev vscode
```

Run `xtool --help` for the CLI. Check the [Actions](https://github.com/unkwnunkw0/xtool-windows/actions) tab for current automated checks.

## Build from source

You need Swift 6.4.3 or newer, Visual Studio C++ Build Tools with the Windows SDK, and Git for Windows (Rust/Cargo is not required — prebuilt `rcodesign` and `swift-idevice` binaries are fetched automatically). Bootstrap installs the pinned vcpkg dependencies; patched Swift dependencies are fetched automatically from the forks pinned in `Package.swift`.

```powershell
git clone --branch windows-2.x https://github.com/unkwnunkw0/xtool-windows.git
Set-Location xtool-windows
. .\Windows\bootstrap.ps1
swift build -c release @XToolWinFlags
```

Keep the dot before the script path: it loads environment variables into the current PowerShell session. If Developer Mode and long paths are not enabled, open PowerShell as Administrator and run `. .\Windows\bootstrap.ps1 -ConfigureWindows`. Use `./Windows/build.ps1` to build and run tests. Packaging a local Release build (`./Windows/package.ps1`) requires SDK archives in `Windows/out/`.

## Credits and license

Originally created by [Kabir Oberai](https://github.com/kabiroberai) and contributors at **[xtool-org/xtool](https://github.com/xtool-org/xtool)**. Released under the [MIT License](LICENSE.md).
