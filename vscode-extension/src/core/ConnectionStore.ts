import { isIPv4 } from "net";
import * as vscode from "vscode";
import { ConnectionSnapshot, IOSDevice } from "./models";

export type Mode = "auto" | "usb" | "wifi";

export class ConnectionStore implements vscode.Disposable {
  private currentSnapshot: ConnectionSnapshot = ConnectionSnapshot.disconnected();
  private readonly changeEmitter = new vscode.EventEmitter<ConnectionSnapshot>();
  public readonly onDidChange = this.changeEmitter.event;

  private saveDevices(devices: IOSDevice[]): Thenable<void> {
    // IOSDevice.toJSON() is the webview payload and intentionally excludes the IP.
    return this.state.update("savedDevices", devices.map(({name, udid, address}) => ({
      name, udid, address
    })));
  }

  public async restoreAddresses(folder: vscode.Uri): Promise<void> {
    const file = vscode.Uri.joinPath(folder, "restore-addresses.json");
    let bytes: Uint8Array;
    try {
      bytes = await vscode.workspace.fs.readFile(file);
    } catch { return; }
    const addresses = JSON.parse(Buffer.from(bytes).toString("utf8")) as Record<string, string>;
    const devices = this.saved.map(d => {
      const ip = addresses[d.udid];
      return !d.address && isIPv4(ip) ? new IOSDevice(d.name, d.transport, d.udid, ip) : d;
    });
    await this.saveDevices(devices);
    await vscode.workspace.fs.delete(file);
  }

  public get saved(): IOSDevice[] {
    return this.state.get<{name: string; udid: string; address?: string}[]>("savedDevices", [])
      .map(d => new IOSDevice(d.name, "saved", d.udid, d.address));
  }

  public devices(found: readonly IOSDevice[]): IOSDevice[] {
    const saved = this.saved;
    const merged = new Map(saved.map(d => [d.udid, d]));
    for (const d of found) {
      merged.set(d.udid, new IOSDevice(d.name, d.transport, d.udid, merged.get(d.udid)?.address));
    }
    return [...merged.values()];
  }

  public async forget(udid: string): Promise<void> {
    await this.saveDevices(this.saved.filter(d => d.udid !== udid));
    await this.state.update("transport." + udid, undefined);
    await this.state.update("frame." + udid, undefined);
    if (this.activeDevice?.udid === udid) this.disconnect();
    else this.changeEmitter.fire(this.snapshot);
  }

  private detectedModel = "";
  private frameOverride = "";
  public get model(): string { return this.frameOverride || this.detectedModel; }

  public chooseFrame(id: string): void {
    if (!this.activeDevice) return;
    this.frameOverride = id;
    void this.state.update("frame." + this.activeDevice.udid, id || undefined);
    this.changeEmitter.fire(this.snapshot);
  }
  public runRoute?: string;

  public setModel(model: string): void {
    if (model === this.detectedModel) return;
    this.detectedModel = model;
    this.changeEmitter.fire(this.snapshot);
  }

  public updateRunRoute(devices: IOSDevice[]): void {
    const routes = devices.find(d => d.udid === this.activeDevice?.udid)?.transport.split(" + ") || [];
    const next = this.mode !== "wifi" && routes.includes("usb") ? "USB"
      : this.mode !== "usb" && routes.includes("wi-fi") ? "Wi-Fi" : undefined;
    if (this.runRoute === next) return;
    this.runRoute = next;
    this.changeEmitter.fire(this.snapshot);
  }

  public sessionId = 0;
  public mode: Mode = "auto";

  public get flags(): string[] {
    return this.mode === "auto" ? [] : [this.mode === "usb" ? "--usb" : "--network"];
  }

  public setMode(mode: Mode): void {
    const device = this.activeDevice;
    if (!device || mode === this.mode) return;
    this.mode = mode;
    void this.state.update("transport." + device.udid, mode);
    this.markConnecting("Switching to " + mode + "...");
  }

  public constructor(private readonly state: vscode.Memento) {
    this.syncContextKey();
  }

  public get snapshot(): ConnectionSnapshot {
    return this.currentSnapshot;
  }

  public get activeDevice(): IOSDevice | null {
    return this.currentSnapshot.device;
  }

  public modeFor(id: string): Mode {
    return this.state.get<Mode>("transport." + id, "auto");
  }

  public selectDevice(device: IOSDevice, direct = false): void {
    if (direct) {
      this.mode = "wifi";
      void this.state.update("transport." + device.udid, this.mode);
    } else this.mode = this.modeFor(device.udid);
    this.markNewSession(device);
  }

  private markNewSession(device: IOSDevice, detail?: string): void {
    this.runRoute = undefined;
    this.detectedModel = "";
    this.frameOverride = this.state.get<string>("frame." + device.udid, "");
    this.sessionId++;
    this.transitionTo(ConnectionSnapshot.connecting(device, detail), true);
  }

  public markConnecting(detail = "Reconnecting..."): void {
    if (this.activeDevice) this.markNewSession(this.activeDevice, detail);
  }

  public reportProgress(detail: string): void {
    if (!this.currentSnapshot.device) {
      return;
    }
    this.transitionTo(ConnectionSnapshot.connecting(this.currentSnapshot.device, detail));
  }

  public markConnected(transport?: string): void {
    if (!this.currentSnapshot.device) {
      return;
    }
    const device = this.currentSnapshot.device;
    if (this.snapshot.phase !== "connected") {
      const others = this.saved.filter(d => d.udid !== device.udid);
      void this.saveDevices([device, ...others]);
    }
    this.transitionTo(ConnectionSnapshot.connected(device, transport));
  }

  public markReconnecting(detail?: string): void {
    if (!this.currentSnapshot.device) {
      return;
    }
    this.transitionTo(ConnectionSnapshot.reconnecting(this.currentSnapshot.device, detail));
  }

  public markError(detail: string): void {
    if (!this.currentSnapshot.device) {
      return;
    }
    this.transitionTo(ConnectionSnapshot.error(this.currentSnapshot.device, detail));
  }

  public disconnect(): void {
    this.transitionTo(ConnectionSnapshot.disconnected());
  }

  private transitionTo(next: ConnectionSnapshot, force = false): void {
    if (!force && this.currentSnapshot.equals(next)) {
      return;
    }
    this.currentSnapshot = next;
    this.syncContextKey();
    this.changeEmitter.fire(next);
  }

  private syncContextKey(): void {
    vscode.commands.executeCommand("setContext", "xtool.deviceConnected", this.currentSnapshot.hasDevice);
  }

  public dispose(): void {
    this.changeEmitter.dispose();
  }
}
