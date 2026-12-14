import * as vscode from "vscode";
import { ConnectionSnapshot, IOSDevice } from "./models";

export type Mode = "auto" | "usb" | "wifi";

export class ConnectionStore implements vscode.Disposable {
  private currentSnapshot: ConnectionSnapshot = ConnectionSnapshot.disconnected();
  private readonly changeEmitter = new vscode.EventEmitter<ConnectionSnapshot>();
  public readonly onDidChange = this.changeEmitter.event;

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

  public selectDevice(device: IOSDevice): void {
    this.mode = this.state.get<Mode>("transport." + device.udid, "auto");
    this.transitionTo(ConnectionSnapshot.connecting(device));
  }

  public markConnecting(detail = "Reconnecting..."): void {
    if (!this.currentSnapshot.device) {
      return;
    }
    this.transitionTo(ConnectionSnapshot.connecting(this.currentSnapshot.device, detail));
  }

  public markConnected(transport?: string): void {
    if (!this.currentSnapshot.device) {
      return;
    }
    this.transitionTo(ConnectionSnapshot.connected(this.currentSnapshot.device, transport));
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

  private transitionTo(next: ConnectionSnapshot): void {
    if (this.currentSnapshot.equals(next)) {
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
