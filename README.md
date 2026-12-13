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
- Поддержка CocoaPods, React Native и Flutter с ограничениями, указанными в `Windows/PORTING.md`.

## Установка готового ZIP

1. Установите Swift for Windows 6.4+, Visual Studio C++ Build Tools с Windows SDK, Git for Windows и Apple Devices из Microsoft Store либо iTunes. Включите Developer Mode и поддержку длинных путей.
2. Скачайте `xtool-windows-x64.zip` и файл `xtool-windows-x64.zip.sha256` со [страницы релизов](https://github.com/unkwnunkw0/xtool-windows/releases), если там опубликован Windows-архив.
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

Список команд: `xtool --help`. Сводка проверенных функций и ограничений находится в [Windows/PORTING.md](Windows/PORTING.md), план и состояние CI — в [Windows/PLAN.md](Windows/PLAN.md).

## Сборка из исходников

Нужны Swift 6.4.3 или новее, Visual Studio C++ Build Tools с Windows SDK, Git for Windows и Rust/Cargo (для локальной сборки Windows-библиотеки `rcodesign`). Bootstrap также устанавливает зафиксированные vcpkg-зависимости и применяет патчи к SwiftPM checkout-ам.

```powershell
git clone --branch windows-2.x https://github.com/unkwnunkw0/xtool-windows.git
Set-Location xtool-windows
. .\Windows\bootstrap.ps1
swift build -c release @XToolWinFlags
```

Точку перед путём оставьте: она загружает переменные окружения в текущий PowerShell. Если Developer Mode и длинные пути ещё не включены, запустите PowerShell от администратора и используйте `. .\Windows\bootstrap.ps1 -ConfigureWindows`. Для сборки и запуска тестов используйте `./Windows/build.ps1`; для локальной упаковки Release-сборки нужны входные архивы SDK из `Windows/out/` — см. [Windows/PORTING.md](Windows/PORTING.md). Автоматическая публикация Windows ZIP настраивается отдельно и требует release-входов, перечисленных там же.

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
- CocoaPods, React Native, and Flutter support, subject to the limitations documented in `Windows/PORTING.md`.

## Install the release ZIP

1. Install Swift for Windows 6.4+, Visual Studio C++ Build Tools with the Windows SDK, Git for Windows, and Apple Devices from the Microsoft Store or iTunes. Enable Developer Mode and long paths.
2. Download `xtool-windows-x64.zip` and `xtool-windows-x64.zip.sha256` from the [releases page](https://github.com/unkwnunkw0/xtool-windows/releases), if a Windows archive has been published.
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

Run `xtool --help` for the CLI. See [Windows/PORTING.md](Windows/PORTING.md) for verified features and limitations, and [Windows/PLAN.md](Windows/PLAN.md) for the plan and CI status.

## Build from source

You need Swift 6.4.3 or newer, Visual Studio C++ Build Tools with the Windows SDK, Git for Windows, and Rust/Cargo (to build the Windows `rcodesign` library locally). Bootstrap installs the pinned vcpkg dependencies and applies patches to SwiftPM checkouts.

```powershell
git clone --branch windows-2.x https://github.com/unkwnunkw0/xtool-windows.git
Set-Location xtool-windows
. .\Windows\bootstrap.ps1
swift build -c release @XToolWinFlags
```

Keep the dot before the script path: it loads environment variables into the current PowerShell session. If Developer Mode and long paths are not enabled, open PowerShell as Administrator and run `. .\Windows\bootstrap.ps1 -ConfigureWindows`. Use `./Windows/build.ps1` to build and run tests. Packaging a local Release build also requires the SDK input archives in `Windows/out/`; see [Windows/PORTING.md](Windows/PORTING.md). Automated publication of the Windows ZIP requires the release inputs documented there.

## Credits and license

Originally created by [Kabir Oberai](https://github.com/kabiroberai) and contributors at **[xtool-org/xtool](https://github.com/xtool-org/xtool)**. Released under the [MIT License](LICENSE.md).
