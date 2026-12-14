import * as vscode from "vscode";
import { ConnectionStore } from "../core/ConnectionStore";
import { DeviceDiscoveryService } from "../core/DeviceDiscoveryService";
import { IOSDevice } from "../core/models";
import { SidebarTemplate } from "./templates/SidebarTemplate";

export class SidebarViewController implements vscode.WebviewViewProvider, vscode.Disposable {
  public static readonly viewType = "xtool.sidebarView";

  private view: vscode.WebviewView | undefined;
  public discoveredDevices: IOSDevice[] = [];
  private scan?: Promise<void>;
  private readonly disposables: vscode.Disposable[] = [];

  public constructor(
    private readonly store: ConnectionStore,
    private readonly discovery: DeviceDiscoveryService,
    private readonly template: SidebarTemplate = new SidebarTemplate()
  ) {
    let session = -1;
    this.disposables.push(this.store.onDidChange(snap => {
      if (snap.device && session !== this.store.sessionId) {
        session = this.store.sessionId;
        void this.refreshDevices();
      }
      this.render();
    }));
  }

  public resolveWebviewView(webviewView: vscode.WebviewView): void {
    this.view = webviewView;
    webviewView.webview.options = { enableScripts: true };
    this.disposables.push(
      webviewView.webview.onDidReceiveMessage((msg) => this.handleMessage(msg))
    );
    void this.refreshDevices();
  }

  public refreshDevices(): Promise<void> {
    if (this.scan) return this.scan;
    this.scan = this.discovery.discoverDevices().then(devices => {
      this.discoveredDevices = devices;
      this.store.updateRunRoute(devices);
    }).finally(() => {
      this.scan = undefined;
      this.render();
    });
    this.render();
    return this.scan;
  }

  private async handleMessage(msg: any): Promise<void> {
    switch (msg.command) {
      case "devices":
        await vscode.commands.executeCommand("xtool.connectDevice");
        break;
      case "editIp":
        await vscode.commands.executeCommand("xtool.connectWifi", this.store.activeDevice?.udid);
        break;
      case "wifi":
        await vscode.commands.executeCommand("xtool.connectWifi");
        break;
      case "scan":
        await this.refreshDevices();
        break;
      case "select": {
        const chosen = this.store.devices(this.discoveredDevices).find((d) => d.udid === msg.udid);
        if (chosen) {
          await vscode.commands.executeCommand("xtool.selectSaved", chosen.udid);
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
      this.store.devices(this.discoveredDevices),
      !!this.scan, this.store.mode, this.store.runRoute
    );
  }

  public dispose(): void {
    while (this.disposables.length) {
      this.disposables.pop()?.dispose();
    }
  }
}
