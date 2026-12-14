import * as vscode from "vscode";
import { ConnectionSnapshot, DeviceState, getXtoolExe, IOSDevice, scanDevices } from "./deviceManager";
import { LivePreviewPanel } from "./livePreviewPanel";

class SidebarProvider implements vscode.WebviewViewProvider {
  private view: vscode.WebviewView | undefined;
  private devices: IOSDevice[] = [];
  private scanning = false;

  constructor(private readonly deviceState: DeviceState) {
    this.deviceState.onDidChange(() => this.render());
  }

  public resolveWebviewView(webviewView: vscode.WebviewView) {
    this.view = webviewView;
    webviewView.webview.options = { enableScripts: true };
    webviewView.webview.onDidReceiveMessage(async (msg) => {
      if (msg.command === "scan") {
        await this.refreshDevices();
      } else if (msg.command === "select" && msg.udid) {
        const found = this.devices.find((d) => d.udid === msg.udid);
        if (found) {
          this.deviceState.selectDevice(found);
          LivePreviewPanel.createOrShow(vscode.Uri.file(""), this.deviceState);
        }
      } else if (msg.command === "disconnect") {
        this.deviceState.disconnect();
      } else if (msg.command === "retry") {
        const dev = this.deviceState.current;
        if (dev) {
          this.deviceState.selectDevice(dev);
          LivePreviewPanel.createOrShow(vscode.Uri.file(""), this.deviceState);
        }
      } else if (msg.command === "preview") {
        vscode.commands.executeCommand("xtool.openLivePreview");
      } else if (msg.command === "runLive") {
        vscode.commands.executeCommand("xtool.devLive");
      } else if (msg.command === "debug") {
        vscode.commands.executeCommand("xtool.setupDebug");
      }
    });
    this.refreshDevices();
  }

  public async refreshDevices() {
    this.scanning = true;
    this.render();
    this.devices = await scanDevices();
    this.scanning = false;
    this.render();
  }

  private formatPhaseLabel(snap: ConnectionSnapshot): string {
    switch (snap.phase) {
      case "connecting":
        return "Connecting...";
      case "connected":
        return "Connected";
      case "reconnecting":
        return "Reconnecting...";
      case "error":
        return `Error: ${snap.detail || "Failed"}`;
      default:
        return "Disconnected";
    }
  }

  private render() {
    if (!this.view) return;
    const snap = this.deviceState.snapshot;
    const current = snap.device;

    const bodyHtml = current
      ? `
        <div class="card">
          <div class="row">
            <div>
              <div class="title">${escapeHtml(current.name)}</div>
              <div class="status-line">
                <span class="dot ${snap.phase}"></span>
                <span>${escapeHtml(this.formatPhaseLabel(snap))}</span>
              </div>
            </div>
            <button class="ghost" data-cmd="disconnect">Disconnect</button>
          </div>
          ${
            snap.phase === "error"
              ? `<button class="secondary full" data-cmd="retry" style="margin-top:8px">Retry Connection</button>`
              : ""
          }
        </div>
        <div class="actions">
          <button class="primary" data-cmd="runLive">Run Live</button>
          <button class="secondary" data-cmd="preview">Open Preview</button>
          <button class="ghost full" data-cmd="debug">Configure F5 Debug</button>
        </div>
      `
      : `
        <div class="status-banner">
          <span class="dot disconnected"></span>
          <span>Disconnected</span>
        </div>
        <div class="section-label">Select iOS Device</div>
        ${
          this.scanning
            ? `<div class="muted">Scanning USB / Wi-Fi...</div>`
            : this.devices.length === 0
              ? `<div class="muted">No iPhone detected. Plug in via USB and trust this PC.</div>`
              : `<div class="dev-list">
                  ${this.devices
                    .map(
                      (d) => `
                    <button class="dev-item" data-udid="${escapeHtml(d.udid)}">
                      <span>${escapeHtml(d.name)}</span>
                      <span class="tag">${escapeHtml(d.transport)}</span>
                    </button>`
                    )
                    .join("")}
                </div>`
        }
        <button class="secondary full" data-cmd="scan" style="margin-top:8px">Refresh Devices</button>
      `;

    this.view.webview.html = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<style>
  * { box-sizing: border-box; }
  body {
    margin: 0;
    padding: 12px;
    font-family: var(--vscode-font-family);
    font-size: 12px;
    color: var(--vscode-foreground);
    background: transparent;
  }
  .status-banner {
    display: flex;
    align-items: center;
    gap: 6px;
    font-size: 11px;
    color: var(--vscode-descriptionForeground);
    margin-bottom: 10px;
  }
  .status-line {
    display: flex;
    align-items: center;
    gap: 6px;
    font-size: 11px;
    color: var(--vscode-descriptionForeground);
    margin-top: 4px;
  }
  .dot {
    width: 7px;
    height: 7px;
    border-radius: 50%;
    flex-shrink: 0;
    background: var(--vscode-descriptionForeground);
  }
  .dot.connecting, .dot.reconnecting {
    background: var(--vscode-editorWarning-foreground, #cca700);
  }
  .dot.connected {
    background: var(--vscode-testing-iconPassed, #73c991);
  }
  .dot.error {
    background: var(--vscode-errorForeground, #f14c4c);
  }
  .section-label {
    font-size: 11px;
    color: var(--vscode-descriptionForeground);
    margin-bottom: 8px;
  }
  .muted {
    color: var(--vscode-descriptionForeground);
    line-height: 1.45;
    padding: 8px 0;
  }
  .dev-list { display: flex; flex-direction: column; gap: 4px; }
  .dev-item {
    width: 100%;
    height: 30px;
    padding: 0 10px;
    display: flex;
    align-items: center;
    justify-content: space-between;
    background: var(--vscode-list-hoverBackground, transparent);
    color: var(--vscode-foreground);
    border: 1px solid var(--vscode-panel-border);
    border-radius: 3px;
    cursor: pointer;
    font-family: inherit;
    font-size: 12px;
  }
  .dev-item:hover { border-color: var(--vscode-focusBorder); }
  .tag { font-size: 10px; text-transform: uppercase; color: var(--vscode-descriptionForeground); }
  .card {
    border: 1px solid var(--vscode-panel-border);
    border-radius: 4px;
    padding: 10px;
    margin-bottom: 10px;
  }
  .row { display: flex; align-items: flex-start; justify-content: space-between; gap: 8px; }
  .title { font-weight: 600; font-size: 12px; }
  .actions { display: flex; flex-direction: column; gap: 6px; }
  button {
    height: 26px;
    border-radius: 3px;
    font-family: inherit;
    font-size: 12px;
    cursor: pointer;
    padding: 0 10px;
  }
  button.primary {
    background: var(--vscode-button-background);
    color: var(--vscode-button-foreground);
    border: none;
  }
  button.primary:hover { background: var(--vscode-button-hoverBackground); }
  button.secondary {
    background: var(--vscode-button-secondaryBackground);
    color: var(--vscode-button-secondaryForeground);
    border: none;
  }
  button.secondary:hover { background: var(--vscode-button-secondaryHoverBackground); }
  button.ghost {
    background: transparent;
    color: var(--vscode-descriptionForeground);
    border: 1px solid var(--vscode-panel-border);
    height: 24px;
    font-size: 11px;
  }
  button.ghost:hover { color: var(--vscode-foreground); }
  .full { width: 100%; }
</style>
</head>
<body>
  ${bodyHtml}
  <script>
    const vscode = acquireVsCodeApi();
    document.querySelectorAll("[data-cmd]").forEach((el) => {
      el.addEventListener("click", () => vscode.postMessage({ command: el.getAttribute("data-cmd") }));
    });
    document.querySelectorAll("[data-udid]").forEach((el) => {
      el.addEventListener("click", () => vscode.postMessage({ command: "select", udid: el.getAttribute("data-udid") }));
    });
  </script>
</body>
</html>`;
  }
}

function escapeHtml(s: string): string {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

let liveTerminal: vscode.Terminal | undefined;
function runInTerminal(args: string[]) {
  if (!liveTerminal || liveTerminal.exitStatus !== undefined) {
    liveTerminal = vscode.window.createTerminal({
      name: "xtool",
      cwd: vscode.workspace.workspaceFolders?.[0]?.uri.fsPath
    });
  }
  liveTerminal.show(true);
  const exe = getXtoolExe();
  const cmd = exe.includes(" ") ? `& "${exe}" ${args.join(" ")}` : `${exe} ${args.join(" ")}`;
  liveTerminal.sendText(cmd);
}

export function activate(context: vscode.ExtensionContext) {
  const deviceState = new DeviceState();
  vscode.commands.executeCommand("setContext", "xtool.deviceConnected", false);

  const sidebar = new SidebarProvider(deviceState);
  context.subscriptions.push(
    vscode.window.registerWebviewViewProvider("xtool.sidebarView", sidebar)
  );

  // Unified Status Bar indicator reflecting exact connection lifecycle
  const statusItem = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Left, 100);
  const updateStatus = () => {
    const snap = deviceState.snapshot;
    const name = snap.device?.name || "iPhone";
    switch (snap.phase) {
      case "connecting":
        statusItem.text = `$(sync~spin) ${name}: Connecting...`;
        statusItem.tooltip = snap.detail || "Opening CoreDevice tunnel...";
        statusItem.command = "xtool.openLivePreview";
        break;
      case "connected":
        statusItem.text = `$(device-mobile) ${name}: Connected`;
        statusItem.tooltip = "iPhone connected — click to open Live Preview";
        statusItem.command = "xtool.openLivePreview";
        break;
      case "reconnecting":
        statusItem.text = `$(sync~spin) ${name}: Reconnecting...`;
        statusItem.tooltip = snap.detail || "Reconnecting to iPhone...";
        statusItem.command = "xtool.openLivePreview";
        break;
      case "error":
        statusItem.text = `$(error) ${name}: Error`;
        statusItem.tooltip = snap.detail || "Connection error — click to open & retry";
        statusItem.command = "xtool.openLivePreview";
        break;
      default:
        statusItem.text = "$(plug) iPhone: Disconnected";
        statusItem.tooltip = "Click to connect an iOS device";
        statusItem.command = "xtool.connectDevice";
        break;
    }
    statusItem.show();
  };
  deviceState.onDidChange(updateStatus);
  updateStatus();
  context.subscriptions.push(statusItem);

  context.subscriptions.push(
    vscode.commands.registerCommand("xtool.connectDevice", async () => {
      const devices = await vscode.window.withProgress(
        { location: vscode.ProgressLocation.Notification, title: "Scanning iOS devices..." },
        () => scanDevices()
      );
      if (devices.length === 0) {
        vscode.window.showWarningMessage("No iOS devices detected. Connect iPhone via USB and trust this PC.");
        return;
      }
      if (devices.length === 1) {
        deviceState.selectDevice(devices[0]);
        LivePreviewPanel.createOrShow(context.extensionUri, deviceState);
        return;
      }
      const picked = await vscode.window.showQuickPick(
        devices.map((d) => ({ label: d.name, description: d.transport, detail: d.udid, dev: d })),
        { placeHolder: "Select iOS device" }
      );
      if (picked) {
        deviceState.selectDevice(picked.dev);
        LivePreviewPanel.createOrShow(context.extensionUri, deviceState);
      }
    }),
    vscode.commands.registerCommand("xtool.disconnectDevice", () => {
      deviceState.disconnect();
    }),
    vscode.commands.registerCommand("xtool.openLivePreview", () => {
      if (!deviceState.current) {
        vscode.commands.executeCommand("xtool.connectDevice");
        return;
      }
      LivePreviewPanel.createOrShow(context.extensionUri, deviceState);
    }),
    vscode.commands.registerCommand("xtool.devLive", async () => {
      if (!deviceState.current) {
        await vscode.commands.executeCommand("xtool.connectDevice");
        if (!deviceState.current) return;
      }
      runInTerminal(["dev", "run", "--live", "-u", deviceState.current.udid]);
      LivePreviewPanel.createOrShow(context.extensionUri, deviceState);
    }),
    vscode.commands.registerCommand("xtool.setupDebug", () => {
      runInTerminal(["dev", "vscode", "--force"]);
    })
  );
}

export function deactivate() {}
