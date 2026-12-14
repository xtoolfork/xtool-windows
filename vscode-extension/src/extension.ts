import * as vscode from "vscode";
import { ConnectionStore } from "./core/ConnectionStore";
import { DeviceDiscoveryService } from "./core/DeviceDiscoveryService";
import { XtoolBinary } from "./core/XtoolBinary";
import { PreviewPanelController } from "./ui/PreviewPanelController";
import { SidebarViewController } from "./ui/SidebarViewController";
import { StatusBarController } from "./ui/StatusBarController";

export class XtoolExtensionApplication implements vscode.Disposable {
  private readonly binary: XtoolBinary;
  private readonly store: ConnectionStore;
  private readonly discovery: DeviceDiscoveryService;
  private readonly sidebarController: SidebarViewController;
  private readonly statusBarController: StatusBarController;
  private readonly previewController: PreviewPanelController;
  private readonly disposables: vscode.Disposable[] = [];

  public constructor(extensionUri: vscode.Uri, state: vscode.Memento) {
    this.binary = new XtoolBinary();
    this.store = new ConnectionStore(state);
    this.discovery = new DeviceDiscoveryService(this.binary);
    this.sidebarController = new SidebarViewController(this.store, this.discovery);
    this.statusBarController = new StatusBarController(this.store);
    this.previewController = new PreviewPanelController(extensionUri, this.binary, this.store);

    this.disposables.push(
      this.binary,
      this.store,
      this.sidebarController,
      this.statusBarController,
      this.previewController
    );
  }

  public register(): void {
    this.disposables.push(
      vscode.window.registerWebviewViewProvider(
        SidebarViewController.viewType,
        this.sidebarController
      ),
      vscode.commands.registerCommand("xtool.connectDevice", () => this.connectDevice()),
      vscode.commands.registerCommand("xtool.disconnectDevice", () => this.store.disconnect()),
      vscode.commands.registerCommand("xtool.openLivePreview", () => this.openLivePreview()),
      vscode.commands.registerCommand("xtool.devLive", () => this.runLiveReload()),
      vscode.commands.registerCommand("xtool.setupDebug", () => this.configureDebug())
    );
  }

  private async connectDevice(): Promise<void> {
    const devices = await vscode.window.withProgress(
      { location: vscode.ProgressLocation.Notification, title: "Scanning iOS devices..." },
      () => this.discovery.discoverDevices()
    );

    if (devices.length === 0) {
      void vscode.window.showWarningMessage(
        "No iOS devices detected. Connect iPhone via USB and trust this PC."
      );
      return;
    }

    if (devices.length === 1) {
      this.store.selectDevice(devices[0]);
      this.previewController.show();
      return;
    }

    const picked = await vscode.window.showQuickPick(
      devices.map((device) => ({
        label: device.name,
        description: device.transport,
        detail: device.udid,
        device
      })),
      { placeHolder: "Select iOS device" }
    );

    if (picked) {
      this.store.selectDevice(picked.device);
      this.previewController.show();
    }
  }

  private async openLivePreview(): Promise<void> {
    if (!this.store.activeDevice) {
      await this.connectDevice();
      return;
    }
    this.previewController.show();
  }

  private async runLiveReload(): Promise<void> {
    if (!this.store.activeDevice) {
      await this.connectDevice();
      if (!this.store.activeDevice) {
        return;
      }
    }
    this.binary.runInTerminal(["dev", "run", "--live", "-u", this.store.activeDevice.udid, ...this.store.flags]);
    this.previewController.show();
  }

  private configureDebug(): void {
    this.binary.runInTerminal(["dev", "vscode", "--force"]);
  }

  public dispose(): void {
    while (this.disposables.length) {
      this.disposables.pop()?.dispose();
    }
  }
}

let app: XtoolExtensionApplication | undefined;

export function activate(context: vscode.ExtensionContext): void {
  app = new XtoolExtensionApplication(context.extensionUri, context.globalState);
  app.register();
  context.subscriptions.push(app);
}

export function deactivate(): void {
  app?.dispose();
  app = undefined;
}
