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
    const name = snapshot.device?.name || "iOS Devices";
    const busy = snapshot.phase === "connecting" || snapshot.phase === "reconnecting";
    const icon = busy ? "sync~spin" : snapshot.phase === "error" ? "error" : "device-mobile";
    const status = snapshot.phase === "connected"
      ? snapshot.statusLabel.replace("Connected via ", "")
      : snapshot.phase === "error" ? "Error" : snapshot.statusLabel;
    this.item.text = `$(${icon}) ${name} \u00b7 ${status} $(chevron-down)`;
    this.item.tooltip = [snapshot.detail, "Choose a device or manage Wi-Fi"].filter(Boolean).join("\n");
    this.item.command = "xtool.connectDevice";
  }

  public dispose(): void {
    this.storeSubscription.dispose();
    this.item.dispose();
  }
}
