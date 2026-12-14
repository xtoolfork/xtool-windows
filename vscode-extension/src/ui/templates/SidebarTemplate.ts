import { ConnectionSnapshot, IOSDevice } from "../../core/models";

export class SidebarTemplate {
  public render(snapshot: ConnectionSnapshot, devices: readonly IOSDevice[], scanning: boolean, mode = "auto", route?: string): string {
    const active = snapshot.device;
    const bodyHtml = active
      ? this.renderConnectedState(snapshot, active, mode, scanning, route)
      : this.renderDevicePickerState(devices, scanning);

    return `<!DOCTYPE html>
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
    document.querySelectorAll("[data-mode]").forEach(el => {
      el.onclick = () => vscode.postMessage({ command: "transport", mode: el.dataset.mode });
    });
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

  private renderConnectedState(snapshot: ConnectionSnapshot, device: IOSDevice, mode: string, scanning: boolean, route?: string): string {
    return `
      <div class="card">
        <div class="row">
          <div>
            <div class="title">${this.escape(device.name)}</div>
            <div class="status-line">
              <span class="dot ${snapshot.phase}"></span>
              <span>${this.escape(snapshot.statusLabel)}</span>
            </div>
          </div>
          <button class="ghost" data-cmd="disconnect">Disconnect</button>
        </div>
        <div style="margin:12px 0 6px">Connection</div>
        <div role="group" aria-label="Connection" style="display:flex;gap:4px">
          ${["auto", "usb", "wifi"].map((key, i) =>
            `<button style="flex:1;padding:6px 2px" class="${key === mode ? "primary" : "secondary"}"
              data-mode="${key}" aria-pressed="${key === mode}">${["Auto","USB","Wi-Fi"][i]}</button>`
          ).join("")}
        </div>
        <div style="margin-top:6px;color:var(--vscode-descriptionForeground)">
          ${mode === "auto" ? "Prefer USB, then Wi-Fi" : mode === "usb" ? "USB cable only" : "Wi-Fi only, even with USB connected"}
        </div>
        ${mode !== "usb" ? `<button class="ghost full" data-cmd="editIp" style="margin-top:6px">${device.address ? "Edit Wi-Fi IP: " + this.escape(device.address) : "Enter Wi-Fi IP"}</button>` : ""}
        ${
          snapshot.phase === "error"
            ? `<button class="secondary full" data-cmd="retry" style="margin-top:8px">Retry Connection</button>`
            : ""
        }
      </div>
      <div class="actions">
        <button class="primary" data-cmd="preview">Open Preview</button>
        <button class="secondary" data-cmd="devices">Switch or manage devices</button>
        <div class="section-label" style="margin:12px 0 0">Development</div>
        <button class="secondary" data-cmd="${route ? "runLive" : "scan"}" ${scanning ? "disabled" : ""}>${scanning ? "Checking devices..." : route ? "Run App via " + route : "Refresh devices"}</button>
        <div class="muted">${route ? "Install this project and rebuild on save." : mode === "wifi" ? "Preview only. Enable Wi-Fi sync or select USB and connect the cable to install apps." : "Connect this device over USB or enable Wi-Fi sync to install apps."}</div>
        <button class="ghost full" data-cmd="debug">Configure F5 Debug</button>
      </div>
    `;
  }

  private renderDevicePickerState(devices: readonly IOSDevice[], scanning: boolean): string {
    const listHtml = scanning
      ? `<div class="muted">Scanning USB / Wi-Fi...</div>`
      : devices.length === 0
        ? `<div class="muted">No devices found. Enter the IP of a paired iPhone on the same Wi-Fi network or connect via USB.</div>`
        : `<div class="dev-list">
            ${devices
              .map(
                (d) => `
              <button class="dev-item" data-udid="${this.escape(d.udid)}">
                <span>${this.escape(d.name)}</span>
                <span class="tag">${this.escape(d.transport === "saved" ? "Saved: " + (d.address || d.udid.slice(-6)) : d.transport)}</span>
              </button>`
              )
              .join("")}
          </div>`;

    return `
      <div class="status-banner">
        <span class="dot disconnected"></span>
        <span>Disconnected</span>
      </div>
      <div class="section-label">Saved &amp; discovered devices</div>
      ${listHtml}
      <button class="secondary full" data-cmd="devices">Manage devices</button>
      <button class="primary full" data-cmd="wifi" style="margin-top:8px">Connect via Wi-Fi</button>
      <button class="secondary full" data-cmd="scan" style="margin-top:8px">Refresh Devices</button>
    `;
  }

  private escape(value: string): string {
    return value
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }
}
