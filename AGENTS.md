# About

xtool is a cross-platform replacement for Xcode (including build system, provisioning, deployment).

This fork targets native Windows x64. Keep Windows changes under #if os(Windows) in Swift.
XKit handles provisioning and device interaction. XToolSupport implements CLI commands.

## Windows development

- Use PowerShell from the checkout root. Run `. .\Windows\bootstrap.ps1` to initialize MSVC, SDK, vcpkg and Swift flags in the current shell.
- Run `swift build --build-tests @XToolWinFlags` then `& .\.build\out\Products\Debug-windows-x86_64\XToolTests-test-runner.exe --testing-library swift-testing`. Check both exit codes. The wrapper `.\Windows\build.ps1` runs both.
- Use `.\Windows\build.ps1 -Release` for release builds. Package with `.\Windows\package.ps1 -Assets <directory>` using the pinned inputs in ci.yml.
- SwiftPM fetches pinned forks and binary bundles. Keep local Packages overrides and Package.resolved out of commits. Verify CI on a clean checkout.
- See skills/xtool/SKILL.md for device commands. Keep credentials and pairing records out of logs.

## Development

- The majority of the code is in the Swift Package. You can use `swift build` / `swift test` / etc for iteration.
- Caveat: on macOS, xtool is distributed as an app bundle (allows entitlements like Keychain). To build the Mac app, use `make mac`. You can then invoke the CLI at `./macOS/Build/xtool`.
- Make sure to run `make lint` (swiftlint) when you're done

## Conventions

- Use modern Swift 6. Strict concurrency is enabled.
- Use swift-dependencies (`@Dependency(\.foo)` / `d.foo`) for Dependency Injection. Passing dependencies around as arguments is an anti-pattern.
- Commits should be in the format `subsystem: imperative description` e.g. `auth: support reading password from stdin`.
- Don't use `Task.detached { ... }`. If you need to escape isolation, you want `Task { @concurrent in ... }` instead.
- Uphold API stability guarantees for consumers who use xtool via the command line interface (e.g. don't remove subcommands or config fields). However, the Swift interface (including `public` types) when consuming xtool itself as a Swift Package is _NOT_ API stable; it's okay to break Swift API.
