# xtool-windows

[English](README.md) · **Русский**

Нативный порт [xtool 2.x](https://github.com/xtool-org/xtool) для Windows 10/11 x64. Собирает и подписывает приложения для iOS на Windows без WSL и Mac. Для запуска и отладки нужен физический iPhone. Симулятор iOS требует macOS.

> [!IMPORTANT]
> Порт основан на экспериментальной ветке xtool 2.x.

## Возможности

- Сборка проектов SwiftPM, `.xcodeproj` и `.xcworkspace` под iOS ARM64. Поддерживаются ресурсы, виджеты и другие расширения.
- Подпись через Apple ID и установка на iPhone. Для загрузки в TestFlight нужны платная команда Apple Developer и ключ App Store Connect.
- Запуск и отладка на iOS 17+ по USB или Wi-Fi, отладка из VS Code, логи, отчёты о сбоях, XCTest и XCUITest. Сборки с `swift-idevice` также поддерживают снимки экрана, касания и свайпы.
- Поддержка CocoaPods, React Native и Flutter. Для Flutter release/profile нужен совместимый `gen_snapshot`.

## Установка из ZIP

1. Установи [Swift 6.4+](https://www.swift.org/install/windows/), Visual Studio C++ Build Tools с Windows SDK, [Git для Windows](https://gitforwindows.org/) и Apple Devices или iTunes. Включи режим разработчика и поддержку длинных путей.
2. Скачай `xtool-windows-x64.zip` и файл `.sha256` со [страницы релизов](https://github.com/unkwnunkw0/xtool-windows/releases), когда архив появится. Сверь хеш, распакуй ZIP и добавь его папку `bin` в `PATH`.
3. Скачай `Xcode.xip` из [Apple Developer Downloads](https://developer.apple.com/download/all/) и запусти настройку.

```powershell
Get-FileHash ./xtool-windows-x64.zip -Algorithm SHA256
xtool doctor
xtool setup
```

`xtool doctor` покажет, чего не хватает. `xtool setup` поможет войти в Apple ID и установить SDK из `Xcode.xip`.

## Первое приложение

Подключи и разблокируй iPhone, затем выполни:

```powershell
xtool new HelloApp
cd HelloApp
xtool dev run --launch
```

Для настройки отладки в VS Code выполни `xtool dev build` и `xtool dev vscode`. Все команды и параметры доступны через `xtool --help`.

## Сборка из исходников

Нужны Swift 6.4.3, Visual Studio C++ Build Tools с Windows SDK, Git для Windows и Rust. Bootstrap устанавливает зависимости vcpkg и накладывает патчи Windows. Из PowerShell с правами администратора можно передать `-ConfigureWindows` для включения режима разработчика и длинных путей.

```powershell
git clone --branch windows-2.x https://github.com/unkwnunkw0/xtool-windows.git
cd xtool-windows
. ./Windows/bootstrap.ps1
swift build -c release @XToolWinFlags
```

Точка перед вызовом bootstrap сохраняет настройки сборки в текущем PowerShell. Для сборки и запуска тестов выполни `./Windows/build.ps1`. Порядок упаковки и список входных архивов описаны в [Windows/PORTING.md](Windows/PORTING.md).

## Авторы и лицензия

Исходный проект создали [Кабир Оберой](https://github.com/kabiroberai) и участники [xtool-org/xtool](https://github.com/xtool-org/xtool). Проект распространяется под [лицензией MIT](LICENSE.md).
