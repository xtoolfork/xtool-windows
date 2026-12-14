import * as vscode from "vscode";
import { ConnectionStore } from "../core/ConnectionStore";
import { DeviceDiscoveryService } from "../core/DeviceDiscoveryService";
import { IOSDevice } from "../core/models";
import { SidebarTemplate } from "./templates/SidebarTemplate";

export class SidebarViewController implements vscode.WebviewViewProvider, vscode.Disposable {
  public static readonly viewType = "xtool.sidebarView";

  private view: vscode.WebviewView | undefined;
  private discoveredDevices: IOSDevice[] = [];
  private isScanning = false;
  private readonly disposables: vscode.Disposable[] = [];

  public constructor(
    private readonly store: ConnectionStore,
    private readonly discovery: DeviceDiscoveryService,
    private readonly template: SidebarTemplate = new SidebarTemplate()
  ) {
    this.disposables.push(this.store.onDidChange(() => this.render()));
  }

  public resolveWebviewView(webviewView: vscode.WebviewView): void {
    this.view = webviewView;
    webviewView.webview.options = { enableScripts: true };
    this.disposables.push(
      webviewView.webview.onDidReceiveMessage((msg) => this.handleMessage(msg))
    );
    void this.refreshDevices();
  }

  public async refreshDevices(): Promise<void> {
    this.isScanning = true;
    this.render();
    this.discoveredDevices = await this.discovery.discoverDevices();
    this.isScanning = false;
    this.render();
  }

  private async handleMessage(msg: any): Promise<void> {
    switch (msg.command) {
      case "scan":
        await this.refreshDevices();
        break;
      case "select": {
        const chosen = this.discoveredDevices.find((d) => d.udid === msg.udid);
        if (chosen) {
          this.store.selectDevice(chosen);
          await vscode.commands.executeCommand("xtool.openLivePreview");
        }
        break;
      }
      case "transport":
        if (this.store.activeDevice && ["auto", "usb", "wifi"].includes(msg.mode)) {
          this.store.setMode(msg.mode);
          await vscode.commands.executeCommand("xtool.openLivePreview");
        }
        break;
      case "disconnect":
        this.store.disconnect();
        break;
      case "retry":
        if (this.store.activeDevice) {
          this.store.selectDevice(this.store.activeDevice);
          await vscode.commands.executeCommand("xtool.openLivePreview");
        }
        break;
      case "preview":
        await vscode.commands.executeCommand("xtool.openLivePreview");
        break;
      case "runLive":
        await vscode.commands.executeCommand("xtool.devLive");
        break;
      case "debug":
        await vscode.commands.executeCommand("xtool.setupDebug");
        break;
    }
  }

  private render(): void {
    if (!this.view) {
      return;
    }
    this.view.webview.html = this.template.render(
      this.store.snapshot,
      this.discoveredDevices,
      this.isScanning, this.store.mode
    );
  }

  public dispose(): void {
    while (this.disposables.length) {
      this.disposables.pop()?.dispose();
    }
  }
}
