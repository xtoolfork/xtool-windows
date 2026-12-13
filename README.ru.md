# xtool-windows

[Русский](README.md#xtool-windows) · [English](README.md#english)

Нативный порт **[xtool-org/xtool](https://github.com/xtool-org/xtool)** 2.x для Windows 10/11 x64. Собирайте, подписывайте и отлаживайте приложения для iOS на Windows без WSL и Mac. Для запуска приложения нужен физический iPhone или iPad; симулятор iOS доступен только на macOS.

## Возможности

- Сборка SwiftPM-пакетов, проектов Xcode (`.xcodeproj`) и рабочих областей (`.xcworkspace`) для iOS ARM64.
- Подпись и provisioning через Apple ID (`xtool auth`) и `rcodesign`.
- Установка и запуск на устройстве, логи, отчёты о сбоях, подключение по USB и Wi-Fi (`xtool pair`).
- Отладка с LLDB и VS Code (`xtool dev run --debug`, `xtool dev vscode`), XCTest/XCUITest и пересборка с перезапуском (`--live`).
- Загрузка подписанной сборки в App Store Connect при наличии платной команды и API-ключа.
- CocoaPods, React Native и Flutter — с ограничениями из [Windows/PORTING.md](Windows/PORTING.md).

## Установка из ZIP

Установите Swift for Windows 6.4+, Visual Studio C++ Build Tools с Windows SDK, Git for Windows, Apple Devices или iTunes. Включите Developer Mode и поддержку длинных путей. Скачайте ZIP и `.sha256` со [страницы релизов](https://github.com/unkwnunkw0/xtool-windows/releases), если там опубликован Windows-архив; проверьте хеш, распакуйте архив и добавьте `bin` в `PATH`.

```powershell
Get-FileHash .\xtool-windows-x64.zip -Algorithm SHA256
xtool doctor
xtool setup
```

`xtool setup` настраивает Apple ID и SDK из `Xcode.xip`, который нужно скачать с [Apple Developer Downloads](https://developer.apple.com/download/all/). Соблюдайте условия Apple.

## Первое приложение

Подключите и разблокируйте устройство, подтвердите доверие компьютеру, затем выполните:

```powershell
xtool new HelloApp
Set-Location HelloApp
xtool dev run --launch
```

Для настройки отладки в VS Code запустите `xtool dev build`, затем `xtool dev vscode`. Полный список команд: `xtool --help`.

## Сборка из исходников

Нужны Swift 6.4.3+, Visual Studio C++ Build Tools с Windows SDK, Git for Windows и Rust/Cargo для локальной сборки `rcodesign`. Bootstrap ставит vcpkg-зависимости и применяет Windows-патчи.

```powershell
git clone --branch windows-2.x https://github.com/unkwnunkw0/xtool-windows.git
Set-Location xtool-windows
. .\Windows\bootstrap.ps1
swift build -c release @XToolWinFlags
```

Точка перед путём нужна, чтобы переменные окружения остались в текущем PowerShell. Если Developer Mode и длинные пути не включены, запустите PowerShell от администратора и выполните `. .\Windows\bootstrap.ps1 -ConfigureWindows`. Сборка с тестами: `./Windows/build.ps1`. Требования к упаковке и CI описаны в [Windows/PORTING.md](Windows/PORTING.md) и [Windows/PLAN.md](Windows/PLAN.md).

Исходный проект создан [Кабиром Обераем](https://github.com/kabiroberai) и участниками **[xtool-org/xtool](https://github.com/xtool-org/xtool)**. Лицензия — [MIT](LICENSE.md).
