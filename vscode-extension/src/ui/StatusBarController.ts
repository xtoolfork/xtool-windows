import * as vscode from "vscode";
import { ConnectionStore } from "../core/ConnectionStore";
import { ConnectionSnapshot } from "../core/models";

export class StatusBarController implements vscode.Disposable {
  private readonly item: vscode.StatusBarItem;
  private readonly storeSubscription: vscode.Disposable;

  public constructor(private readonly store: ConnectionStore) {
    this.item = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Left, 100);
    this.storeSubscription = this.store.onDidChange((snap) => this.render(snap));
    this.render(this.store.snapshot);
    this.item.show();
  }

  private render(snapshot: ConnectionSnapshot): void {
    const deviceName = snapshot.device?.name || "iPhone";
    switch (snapshot.phase) {
      case "connecting":
        this.item.text = `$(sync~spin) ${deviceName}: Connecting...`;
        this.item.tooltip = snapshot.detail || "Opening CoreDevice tunnel...";
        this.item.command = "xtool.openLivePreview";
        break;
      case "connected":
        this.item.text = `$(device-mobile) ${deviceName}: ${snapshot.statusLabel}`;
        this.item.tooltip = "iPhone connected — click to open Live Preview";
        this.item.command = "xtool.openLivePreview";
        break;
      case "reconnecting":
        this.item.text = `$(sync~spin) ${deviceName}: Reconnecting...`;
        this.item.tooltip = snapshot.detail || "Reconnecting to iPhone...";
        this.item.command = "xtool.openLivePreview";
        break;
      case "error":
        this.item.text = `$(error) ${deviceName}: Error`;
        this.item.tooltip = snapshot.detail || "Connection error — click to open & retry";
        this.item.command = "xtool.openLivePreview";
        break;
      default:
        this.item.text = "$(plug) iPhone: Disconnected";
        this.item.tooltip = "Click to connect an iOS device";
        this.item.command = "xtool.connectDevice";
        break;
    }
  }

  public dispose(): void {
    this.storeSubscription.dispose();
    this.item.dispose();
  }
}
