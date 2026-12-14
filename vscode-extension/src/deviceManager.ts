import * as vscode from "vscode";
import * as cp from "child_process";

export interface IOSDevice {
  name: string;
  transport: string;
  udid: string;
}

export type ConnectionPhase =
  | "disconnected"
  | "connecting"
  | "connected"
  | "reconnecting"
  | "error";

export interface ConnectionSnapshot {
  phase: ConnectionPhase;
  device?: IOSDevice;
  detail?: string;
}

export function getXtoolExe(): string {
  return vscode.workspace.getConfiguration("xtool").get<string>("executablePath", "xtool") || "xtool";
}

export function parseDevicesOutput(stdout: string): IOSDevice[] {
  const devices: IOSDevice[] = [];
  for (const raw of stdout.split(/\r?\n/)) {
    const line = raw.trim();
    if (!line) continue;
    const m = line.match(/^(.+?)\s*\[([^\]]+)\]:\s*(\S+)$/);
    if (m) {
      devices.push({ name: m[1].trim(), transport: m[2].trim(), udid: m[3].trim() });
    }
  }
  return devices;
}

export function formatDeviceError(raw: string): string {
  const s = raw.replace(/\s+/g, " ").trim();
  if (/locked|passcode|PasswordProtected/i.test(s)) {
    return "iPhone is locked — unlock screen";
  }
  if (/trust|pair|Pairing/i.test(s)) {
    return "Trust this computer on iPhone";
  }
  if (/Developer Mode|DeveloperDiskImage|DDI/i.test(s)) {
    return "Enable Developer Mode on iPhone";
  }
  if (/not found|No device|Waiting for device|disconnected|EOF/i.test(s)) {
    return "Device disconnected — check USB cable";
  }
  return s.length > 72 ? s.slice(0, 72) + "..." : s || "Connection failed";
}

export function scanDevices(): Promise<IOSDevice[]> {
  return new Promise((resolve) => {
    cp.execFile(getXtoolExe(), ["devices"], { timeout: 8000 }, (err, stdout) => {
      if (err) {
        resolve([]);
        return;
      }
      resolve(parseDevicesOutput(stdout));
    });
  });
}

export class DeviceState {
  private _snapshot: ConnectionSnapshot = { phase: "disconnected" };
  private readonly _onDidChange = new vscode.EventEmitter<ConnectionSnapshot>();
  public readonly onDidChange = this._onDidChange.event;

  public get snapshot(): ConnectionSnapshot {
    return this._snapshot;
  }

  public get current(): IOSDevice | undefined {
    return this._snapshot.device;
  }

  public selectDevice(dev: IOSDevice) {
    this._snapshot = { phase: "connecting", device: dev, detail: "Opening CoreDevice tunnel..." };
    vscode.commands.executeCommand("setContext", "xtool.deviceConnected", true);
    this._onDidChange.fire(this._snapshot);
  }

  public disconnect() {
    this._snapshot = { phase: "disconnected" };
    vscode.commands.executeCommand("setContext", "xtool.deviceConnected", false);
    this._onDidChange.fire(this._snapshot);
  }

  public setPhase(phase: ConnectionPhase, detail?: string) {
    if (!this._snapshot.device && phase !== "disconnected") return;
    if (this._snapshot.phase === phase && this._snapshot.detail === detail) return;
    this._snapshot = {
      phase,
      device: phase === "disconnected" ? undefined : this._snapshot.device,
      detail
    };
    if (phase === "disconnected") {
      vscode.commands.executeCommand("setContext", "xtool.deviceConnected", false);
    }
    this._onDidChange.fire(this._snapshot);
  }
}
