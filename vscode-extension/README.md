# xtool for VS Code (Windows iOS Development)

Minimalist VS Code extension for [xtool-windows](https://github.com/xtoolfork/xtool-windows).

## Features

- **Device-First Workflow:** Connect any iOS 17+ device over USB/Wi-Fi with clear connection lifecycle states (`Disconnected`, `Connecting`, `Connected`, `Reconnecting`, `Error`).
- **Live iPhone Mirroring & Touch Control:** Persistent `xtool control stream` CoreDevice pipeline with WebGL2 GPU trilinear mipmap Retina rendering, interactive tap/swipe forwarding, and precision iPhone hardware bezel.
- **Native Live Reload:** 1-click `xtool dev run --live` integration that automatically rebuilds, signs, installs, and relaunches on save.
- **F5 LLDB Debugging:** 1-click `.vscode/launch.json` + `tasks.json` setup via `xtool dev vscode`.

## Devices

Click the device in the status bar or choose **Devices** in Preview to switch iPhones, change connection mode, enter a Wi-Fi IP, disconnect, or forget a saved device. After the first preview frame, xtool remembers the device and its manual IP locally. Saved devices may be offline. Forgetting a device removes its saved settings without removing Apple pairing.

**Run App with Live Reload** builds and installs your project. It is optional for screen mirroring. Direct IP preview uses an existing Apple pairing record. Run App over Wi-Fi requires network discovery.

## Connection mode

Select an iPhone in the xtool sidebar, then choose **Auto**, **USB** or **Wi-Fi** under Connection. Auto prefers USB and checks for transport changes every four seconds. Wi-Fi requires a paired device with Wi-Fi sync enabled on the same network.

Changing modes restarts Live Preview. The sidebar and status bar show the active transport once connected. The choice is saved per device and applies to the next Run Live invocation. Restart an existing Run Live command to apply the change.

## Build & Install Locally

```powershell
cd vscode-extension
npm.cmd install
npm.cmd run build
npm.cmd run package
code --install-extension xtool-windows.vsix --force
```
