# План и состояние порта Windows

Обновлено: 2026-12-12. Русский раздел — основной; английская версия ниже.

## Текущее состояние

- **Сборка:** Windows-ветка использует Swift 6.4.3+, MSVC/Windows SDK, vcpkg и набор Windows-патчей из `Windows/patches/`. `Windows/bootstrap.ps1` готовит окружение и применяется повторно.
- **Проверки:** `.github/workflows/windows.yml` на `windows-latest` устанавливает Swift, запускает bootstrap, собирает тестовый runner и выполняет Swift Testing. Локально проходили 172 теста в 30 наборах. Актуальный статус CI смотрите во вкладке [Actions](https://github.com/unkwnunkw0/xtool-windows/actions); не считайте зелёным запуск, который ещё выполняется.
- **Пакетирование:** `Windows/package.ps1` собирает `xtool-windows-x64.zip`, проверяет DLL-зависимости, запускает `xtool doctor` и создаёт SHA-256. Нужны Windows Release-сборка и два SDK-архива в `Windows/out/`.
- **Релизный workflow:** Windows job добавлен в `.github/workflows/release.yml` для тегов `v*`. До публикации должны быть настроены входной тег и SHA-256 переменные `XTOOL_WINDOWS_*`, а входной GitHub Release должен содержать SDK и Rust-артефакты. Смотрите [Windows/PORTING.md](PORTING.md) для полного списка.
- **Зависимости:** в `Windows/patches/` 15 патчей, пока накладываемых bootstrap через `swift package edit`. Подготовлены форки с Windows-ветками для 10 из 15 зависимостей; оставшиеся 5 не опубликованы. `Package.swift` ещё не переключён на форки, поэтому обычная сборка не зависит от того, опубликованы ли все форки.
- **Rust:** для обычной локальной сборки bootstrap собирает `swift-rcodesign` из исходников и требует Rust/Cargo. `swift-idevice` подключается отдельно через `XTL_IDEVICE=1` или `XTL_IDEVICE_PATH`; релизный workflow использует заранее подготовленные артефакты из входного релиза.
- **Функциональные границы:** симулятор iOS требует macOS. Запуск и отладка требуют физического устройства. Flutter Release/Profile требует совместимый `gen_snapshot`; состояние других проверок и оговорки по интеграциям приведены в `Windows/PORTING.md`.

## Следующие шаги

1. Завершить и проверить публикацию пяти оставшихся dependency forks; затем сверить URL и ревизии с `Package.resolved`.
2. После этого отдельно согласовать переключение `Package.swift` с патчей на форки и убедиться, что macOS/Linux-зависимости не изменились.
3. Пройти Windows CI на свежем checkout и исправить все ошибки до зелёного статуса.
4. Подготовить входной GitHub Release с архивами и SHA-256, проверить теговый Windows workflow и ZIP на чистой Windows-машине.
5. Только после проверки публиковать пользовательский Windows ZIP как релизный артефакт.

## English

Updated: 2026-12-12. The Russian section above is the primary version.

### Current status

- **Build:** the Windows branch uses Swift 6.4.3+, MSVC/Windows SDK, vcpkg, and the patches in `Windows/patches/`. `Windows/bootstrap.ps1` prepares the environment and is designed to be rerun.
- **Checks:** `.github/workflows/windows.yml` runs on `windows-latest`, installs Swift, bootstraps the environment, builds the test runner, and runs Swift Testing. Locally, 172 tests in 30 suites have passed. Check [Actions](https://github.com/unkwnunkw0/xtool-windows/actions) for the latest CI result; a running workflow is not a pass.
- **Packaging:** `Windows/package.ps1` creates `xtool-windows-x64.zip`, checks the DLL dependency closure, runs `xtool doctor`, and writes a SHA-256 file. It needs a Windows Release build and two SDK archives in `Windows/out/`.
- **Release workflow:** a Windows job is configured in `.github/workflows/release.yml` for `v*` tags. Configure the input tag and `XTOOL_WINDOWS_*` SHA-256 variables first; the input GitHub Release must contain the SDK and Rust assets. See [Windows/PORTING.md](PORTING.md) for the full list.
- **Dependencies:** 15 patches in `Windows/patches/` are currently applied by bootstrap through `swift package edit`. Windows branches have been published for 10 of 15 dependency forks; five remain unpublished. `Package.swift` has not switched to those forks, so the regular build does not depend on all forks being published.
- **Rust:** a normal local build uses bootstrap to build `swift-rcodesign` from source and requires Rust/Cargo. `swift-idevice` is opt-in through `XTL_IDEVICE=1` or `XTL_IDEVICE_PATH`; the release workflow uses prebuilt assets from the input release.
- **Limits:** the iOS Simulator requires macOS. Running and debugging require a physical device. Flutter Release/Profile requires a compatible `gen_snapshot`. See `Windows/PORTING.md` for integration status and other limitations.

### Next steps

1. Publish and verify the five remaining dependency forks, then compare their URLs and revisions with `Package.resolved`.
2. Separately approve switching `Package.swift` from patches to forks, and verify that macOS/Linux dependencies remain unchanged.
3. Get Windows CI green from a fresh checkout and resolve any failures.
4. Prepare an input GitHub Release with archives and SHA-256 values, then validate the tag workflow and ZIP on a clean Windows machine.
5. Publish the user-facing Windows ZIP only after that validation.
