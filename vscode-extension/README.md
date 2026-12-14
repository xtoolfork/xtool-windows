# xtool for VS Code (Windows iOS Development)

Minimalist VS Code extension for [xtool-windows](https://github.com/xtoolfork/xtool-windows).

## Features

- **Device-First Workflow:** Connect any iOS 17+ device over USB/Wi-Fi with clear connection lifecycle states (`Disconnected`, `Connecting`, `Connected`, `Reconnecting`, `Error`).
- **Live iPhone Mirroring & Touch Control:** Persistent `xtool control stream` CoreDevice pipeline with WebGL2 GPU trilinear mipmap Retina rendering, interactive tap/swipe forwarding, and precision iPhone hardware bezel.
- **Native Live Reload:** 1-click `xtool dev run --live` integration that automatically rebuilds, signs, installs, and relaunches on save.
- **F5 LLDB Debugging:** 1-click `.vscode/launch.json` + `tasks.json` setup via `xtool dev vscode`.

## Build & Install Locally

```powershell
cd vscode-extension
npm.cmd install
npm.cmd run build
npm.cmd run package
code --install-extension xtool-windows.vsix --force
```
