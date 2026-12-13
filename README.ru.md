<div align="center">

# xtool-windows

**Нативная разработка под iOS на Windows — без WSL и без Mac.**

[![CI](https://github.com/xtoolfork/xtool-windows/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/xtoolfork/xtool-windows/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/xtoolfork/xtool-windows?include_prereleases&label=release)](https://github.com/xtoolfork/xtool-windows/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE.md)

[English](README.md) · **Русский**

</div>

---

Нативный порт и расширенный дистрибутив **[xtool-org/xtool](https://github.com/xtool-org/xtool)** 2.x для Windows 10/11 (x64).  
Собирайте, подписывайте, устанавливайте, отлаживайте, тестируйте и загружайте iOS-приложения в TestFlight прямо с Windows на базе официального движка `swift-build` от Apple и реального iPhone или iPad.

> [!IMPORTANT]
> Проект основан на экспериментальной архитектуре `xtool` 2.x. Для запуска и отладки требуется физическое устройство iOS — симулятор iOS доступен только на macOS.

## Быстрая установка (одной командой)

Откройте **PowerShell** и выполните:

```powershell
irm https://raw.githubusercontent.com/xtoolfork/xtool-windows/main/Windows/install.ps1 | iex
```

Установщик автоматически:
- проверит и доустановит недостающие зависимости через `winget` (Swift 6.4+, Visual Studio C++ Build Tools, Git for Windows, Apple Devices);
- включит **Developer Mode** и **Long Paths** (один UAC-запрос, если ещё не включены);
- скачает последний `xtool-windows-x64.zip`, сверит **SHA-256** и распакует в `%LOCALAPPDATA%\xtool`;
- добавит `xtool` и `xtoolw` в пользовательский `PATH` и зарегистрирует **xtool for Windows** в «Установленных приложениях» Windows;
- запустит `xtool doctor` для проверки окружения.

Если не хватает компонентов, CLI останется установленным. Следуйте подсказкам, выполните `xtool setup`, затем повторите `xtool doctor`. При обновлении старая папка сохраняется рядом с новой. Деинсталлятор снимает регистрацию и убирает путь из PATH. Оставшиеся файлы можно проверить и удалить вручную.

В Windows файловое хранилище XKit использует DPAPI текущего пользователя. Старые записи шифруются при первом чтении. Предыдущие версии не смогут прочитать их после миграции и могут потребовать повторного входа.

При прямом запуске `Windows/install.ps1` доступны флаги: `-CocoaPods`, `-ReactNative`, `-SkipPrereqs`, `-Yes`, `-Bundle <путь-к-zip>`.

### Графический установщик (`.exe`) и ручной ZIP

- **Установщик `.exe`:** скачайте `xtool-windows-v*-x64-setup.exe` со страницы [Releases](https://github.com/xtoolfork/xtool-windows/releases) и запустите мастер установки (ставит в `%LOCALAPPDATA%\xtool`, прописывает `xtool` / `xtoolw` в `PATH` и регистрирует в «Установленных приложениях»).
- **Ручной ZIP:** скачайте `xtool-windows-v*-x64.zip` и `.sha256` со страницы [Releases](https://github.com/xtoolfork/xtool-windows/releases), проверьте хеш, распакуйте и добавьте папку `bin` в `PATH`:

```powershell
Get-FileHash .\xtool-windows-v*-x64.zip -Algorithm SHA256
xtool doctor
```

## Первичная настройка и первое приложение

1. Скачайте `Xcode.xip` из [Apple Developer Downloads](https://developer.apple.com/download/all/) (с соблюдением условий Apple).
2. Войдите в Apple ID и установите Darwin SDK:

```powershell
xtool setup
```

3. Подключите и разблокируйте iPhone/iPad (подтвердите доверие компьютеру), затем создайте и запустите первое приложение:

```powershell
xtool new HelloApp
Set-Location HelloApp
xtool dev run --launch
```

4. Настройте **отладку по F5 в VS Code** (`lldb-dap`):

```powershell
xtool dev build
xtool dev vscode
```

## Возможности

- **Нативная система сборки:** компилирует SwiftPM-пакеты (`Package.swift`), проекты Xcode (`.xcodeproj`) и рабочие области (`.xcworkspace`) в `arm64` iOS-приложения через официальный `swift-build` и пропатченный линкер `ld64.lld`.
- **Ресурсы, расширения и макросы:** компилирует `.xcassets`, `.storyboard`/`.xib`, `.xcdatamodeld` (Core Data) и `.xcstrings` (String Catalogs); поддерживает App Extensions, виджеты, ExtensionKit, App Clips и макросы SwiftData/Foundation.
- **Автоматическая подпись и provisioning:** вход через бесплатный или платный Apple ID (`xtool auth`), автоматический выпуск сертификатов, App ID, capabilities и профилей, подпись бандлов через `rcodesign`.
- **Инструменты для iOS 17+ CoreDevice (включены по умолчанию):**
  - запуск и пошаговая отладка `lldb` по USB и Wi-Fi (`xtool pair`, `xtool dev run --debug`, `xtool dev vscode`);
  - выгрузка системных символов `dyld` shared cache с устройства (`xtool symbols`) для быстрого старта `lldb` и полных системных стектрейсов;
  - стрим живых логов (`xtool logs`) и скачивание символизированных краш-репортов (`xtool crashes --pull`);
  - запуск `XCTest` / `XCUITest` на устройстве (`xtool dev test`) и авто-пересборка при сохранении (`xtool dev run --live`);
  - скриншоты и HID-управление экраном через CoreDevice без агентов на телефоне (`xtool control screenshot | tap | swipe | type | button`).
- **Загрузка в TestFlight / App Store Connect:** прямой аплоад `.ipa` через официальный App Store Connect API (`xtool dev upload`) без Transporter и `altool`.
- **Кроссплатформенные фреймворки:** нативные Windows-шимы и бэкенды сборки для **CocoaPods**, **React Native** (включая Hermes) и **Flutter** (Debug JIT и Release/Profile AOT через `XTOOL_GEN_SNAPSHOT`).

## Сравнение с оригинальным `xtool` (2.x)

| Возможность | Оригинальный `xtool` (2.x) | `xtool-windows` |
|---|---|---|
| **Нативный Windows (без WSL и `usbipd-win`)** | ❌ Только WSL | ✅ Нативный `xtool.exe` (AMDS USB и Wi-Fi) |
| **Linux и macOS** | ✅ | ✅ (Windows-код изолирован через `#if os(Windows)`) |
| **SwiftPM, `.xcodeproj`, `.xcworkspace` (`swift-build`)** | ✅ | ✅ + авто-починка симлинков и невалидных NTFS-путей |
| **Проекты без app-таргета (фреймворки / библиотеки)** | ❌ | ✅ |
| **Компиляция ресурсов (`.xcassets`, `.storyboard`, `.xib`, `.xcdatamodeld`, `.xcstrings`)** | ❌ на Linux/WSL *(только macOS)* | ✅ Вшиты `actool`, `ibtool`, `momc`, `mapc`, `xcstringstool` |
| **App Extensions, виджеты, ExtensionKit, App Clips** | 🟡 Базово | ✅ Полная поддержка + скоупинг entitlements |
| **Макросы SwiftData и Foundation** | ❌ | ✅ Встроены в `OpenAppleMacrosServer` |
| **Авто-подпись и Apple ID 2FA (бесплатный и платный)** | ✅ | ✅ + расширенные capabilities (VPN, Network Extension, iCloud, Wallet и др.) |
| **iOS 17+ CoreDevice (RSD / DDI / debugserver)** | ❌ *(отключено в апстриме)* | ✅ Включено по умолчанию (`swift-idevice`) + свой распаковщик `iOS_DDI.dmg` |
| **Пошаговая отладка (`lldb` + VS Code F5 `lldb-dap`)** | ❌ на Linux/WSL | ✅ `xtool dev run --debug` + `xtool dev vscode` |
| **Wi-Fi пейринг и запуск/отладка без кабеля** | ❌ | ✅ `xtool pair` (USB и напрямую по `--address`) |
| **Выгрузка системных символов (`dyld` shared cache)** | ❌ | ✅ `xtool symbols` |
| **Живые логи и символизированные краш-репорты** | ❌ | ✅ `xtool logs` и `xtool crashes --pull` |
| **Список приложений и проверка подписи** | ❌ | ✅ `xtool apps --details` |
| **Удалённые скриншоты и HID-управление (без агентов)** | ❌ | ✅ `xtool control` (`screenshot`, `tap`, `swipe`, `type`, `button`) |
| **Запуск `XCTest` / `XCUITest` на устройстве** | ❌ | ✅ `xtool dev test` |
| **Пересборка и перезапуск при сохранении (устройство)** | ❌ *(только симулятор на macOS)* | ✅ `xtool dev run --live` |
| **Прямая загрузка `.ipa` в TestFlight / App Store Connect** | ❌ | ✅ `xtool dev upload` (с Unix-правами `0755` в ZIP) |
| **CocoaPods + React Native (Hermes)** | ❌ на Windows | ✅ Нативные шимы (`Windows/cocoapods/`) + эмуляция `rsync` |
| **Flutter (Debug JIT и Release/Profile AOT)** | ❌ | ✅ `xtool flutter-backend` (AOT через `XTOOL_GEN_SNAPSHOT`) |
| **Диагностика и установка в 1 команду** | ❌ | ✅ `xtool doctor` + `install.ps1` (`PATH` + «Установленные приложения») |
| **iOS Simulator + Hot Reload (`--watch`)** | ✅ *(только macOS)* | 🟡 *(только macOS; на Windows — реальный iPhone + `--live`)* |

## Основные команды CLI

| Группа | Команда | Назначение |
|---|---|---|
| **Настройка** | `xtool doctor` | Проверка окружения и точные команды исправления |
| | `xtool setup` | Вход в Apple ID и установка Darwin SDK из `Xcode.xip` |
| | `xtool auth` / `xtool sdk` | Управление авторизацией и Darwin SDK |
| **Разработка** | `xtool new <Name>` | Создание нового SwiftPM iOS-проекта |
| | `xtool dev build [--sign] [--ipa]` | Сборка `.app` или подписанного `.ipa` |
| | `xtool dev run [--launch \| --debug \| --live]` | Сборка, подпись, установка и запуск/отладка на iPhone |
| | `xtool dev test` | Сборка и прогон `XCTest` / `XCUITest` на устройстве |
| | `xtool dev upload` | Release-сборка, distribution-подпись и загрузка в TestFlight |
| | `xtool dev vscode` | Генерация `.vscode/tasks.json` и `launch.json` для F5 |
| | `xtool dev build-server` | BSP build server для `sourcekit-lsp` |
| | `xtool ds` | Управление командами, сертификатами, App ID и профилями |
| **Устройство** | `xtool devices` / `xtool apps` | Список подключённых устройств и установленных приложений |
| | `xtool install` / `uninstall` / `launch` | Установка, удаление и запуск приложений |
| | `xtool pair` / `xtool symbols` | Пейринг для Wi-Fi отладки; выгрузка системных символов |
| | `xtool logs` / `xtool crashes` | Стрим живых логов; скачивание и символизация крашей |
| | `xtool control` | Скриншоты, тапы, свайпы, ввод текста и аппаратные кнопки (iOS 17+) |

Полный список опций: `xtool --help` и `xtool help <команда>`.

## Flutter и React Native

### Flutter (iOS на Windows)

`xtool dev build` сам находит папку `ios/` из корня Flutter-проекта, перехватывает macOS-фазы `xcode_backend.sh` и выполняет их нативно через встроенный `xtool flutter-backend`:

```powershell
# Из корня вашего Flutter-проекта:
flutter pub get
xtool dev build
```

- **Debug:** собирает `Runner.app` с `Flutter.framework` (JIT) и `App.framework` (Dart kernel + assets).
- **Release / Profile (AOT):** укажите в `XTOOL_GEN_SNAPSHOT` путь к Windows-сборке `gen_snapshot.exe` под iOS `arm64`, совпадающей с ревизией движка Flutter (`<flutter>/bin/internal/engine.version`, например из `xcross-compilers`), и запустите `xtool dev build -c release`.

### React Native и CocoaPods

Установите Ruby/CocoaPods + Node.js и автоматически подключите Windows-шим CocoaPods:

```powershell
.\Windows\install.ps1 -CocoaPods -ReactNative
```

Затем из корня проекта React Native (`xtool dev build` сам найдёт `ios/`):

```powershell
npm ci
pod install --project-directory=ios
xtool dev build
```

В бандл `xtool` уже входят Windows-шим CocoaPods (`share/cocoapods/xtool_cocoapods_windows.rb`, подключается через `RUBYOPT`), обёртки `xcrun` / `ld` / `ipconfig` и встроенная эмуляция `rsync`, поэтому `pod install` и сборка Hermes-бандла работают нативно на Windows.

## Сборка из исходников

Нужны: **Swift 6.4.3+**, **Visual Studio C++ Build Tools** (с Windows SDK) и **Git for Windows**.  
Rust/Cargo **не требуется** — готовые бинарники `rcodesign` и `swift-idevice` для Windows скачиваются автоматически через SwiftPM.

```powershell
git clone https://github.com/xtoolfork/xtool-windows.git
Set-Location xtool-windows
. .\Windows\bootstrap.ps1
swift build -c release @XToolWinFlags
```

> Оставьте точку перед `bootstrap.ps1`, чтобы переменные окружения и `@XToolWinFlags` остались в текущей сессии PowerShell.  
> Если Developer Mode или длинные пути ещё не включены, запустите PowerShell от администратора с флагом `-ConfigureWindows`.

- **Сборка и запуск юнит-тестов:** `./Windows/build.ps1`
- **Упаковка автономного ZIP:** `./Windows/package.ps1` (требуются архивы Darwin toolset и OpenAppleMacrosServer в `Windows/out/`, доступны в релизе `windows-inputs-1`).

## Политика подписи кода

Бесплатная подпись кода предоставляется [SignPath.io](https://signpath.io/), сертификат — [SignPath Foundation](https://signpath.org/).

- **Коммиттеры и ревьюеры:** мейнтейнеры репозитория в организации [`xtoolfork`](https://github.com/xtoolfork).
- **Приватность:** `xtool-windows` не собирает и не отправляет телеметрию. Сетевые запросы выполняются только к сервисам Apple Developer, GitHub Releases или адресам, явно заданным пользователем.

## Благодарности и лицензия

Оригинальный проект создан [Kabir Oberai](https://github.com/kabiroberai) и контрибьюторами **[xtool-org/xtool](https://github.com/xtool-org/xtool)**.  
Распространяется под лицензией [MIT](LICENSE.md).
