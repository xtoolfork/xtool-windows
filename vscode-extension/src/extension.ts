import * as vscode from "vscode";
import * as fs from "fs";
import * as path from "path";
import { isIPv4 } from "net";
import { frames } from "./ui/templates/PhoneFrames";
import { IOSDevice } from "./core/models";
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

  public async register(folder: vscode.Uri): Promise<void> {
    await this.store.restoreAddresses(folder).catch(() => vscode.window.showWarningMessage("Could not restore Wi-Fi IP. Use Enter Wi-Fi IP to update it."));
    this.disposables.push(
      vscode.window.registerWebviewViewProvider(
        SidebarViewController.viewType,
        this.sidebarController
      ),
      vscode.commands.registerCommand("xtool.connectWifi", (id?: string) => this.connectWifi(id)),
      vscode.commands.registerCommand("xtool.selectSaved", (id: string) => this.selectSaved(id)),
      vscode.commands.registerCommand("xtool.connectDevice", () => this.connectDevice()),
      vscode.commands.registerCommand("xtool.disconnectDevice", () => this.store.disconnect()),
      vscode.commands.registerCommand("xtool.openLivePreview", () => this.openLivePreview()),
      vscode.commands.registerCommand("xtool.devLive", () => this.runLiveReload()),
      vscode.commands.registerCommand("xtool.setupDebug", () => this.configureDebug())
    );
  }

  private async selectSaved(id: string): Promise<void> {
    const device = this.store.devices(this.sidebarController.discoveredDevices).find(d => d.udid === id);
    if (!device) return;
    if (device.transport === "saved" && !device.address && this.store.modeFor(id) === "wifi") {
      return this.connectWifi(id);
    }
    this.store.selectDevice(device);
    await this.previewController.show();
  }

  private async connectWifi(id?: string): Promise<void> {
    const folder = path.join(process.env.ProgramData || "C:/ProgramData", "Apple", "Lockdown");
    const files = await fs.promises.readdir(folder).catch(() => [] as string[]);
    const ids = files.filter(f => /^(?:[a-f0-9]{8}-[a-f0-9]{16}|[a-f0-9]{40})\.plist$/i.test(f))
      .map(f => f.slice(0, -6));
    if (!ids.length) {
      void vscode.window.showWarningMessage("No Apple pairing record found. Connect via USB once and tap Trust on your iPhone.");
      return;
    }
    const udid = id && ids.includes(id) ? id : ids.length === 1 ? ids[0] : await vscode.window.showQuickPick(ids, {
      placeHolder: "Choose the paired iPhone by UDID"
    });
    if (!udid) return;
    const saved = this.store.saved.find(d => d.udid === udid);
    const address = await vscode.window.showInputBox({
      value: saved?.address,
      title: "Connect Live Preview via Wi-Fi",
      prompt: "On iPhone, open Settings > Wi-Fi > (i) beside the connected network. Enter its IPv4 address.",
      placeHolder: "192.168.1.25",
      validateInput: value => isIPv4(value.trim()) ? undefined : "Enter an IPv4 address"
    });
    if (!address) return;
    this.store.selectDevice(new IOSDevice(saved?.name || "iPhone", "wi-fi", udid, address.trim()), true);
    await this.previewController.show();
  }

  private async connectDevice(): Promise<void> {
    await this.sidebarController.refreshDevices();
    const devices = this.store.devices(this.sidebarController.discoveredDevices);
    const active = this.store.activeDevice;
    type Item = vscode.QuickPickItem & { device?: IOSDevice; action?: string };
    const items: Item[] = devices.map(device => ({
      label: (device.udid === active?.udid ? "$(check) " : "$(device-mobile) ") + device.name,
      description: device.udid === active?.udid ? this.store.snapshot.statusLabel : device.transport,
      detail: [device.address, "ID ..." + device.udid.slice(-6)].filter(Boolean).join(" | "),
      device
    }));
    items.push({ label: "$(radio-tower) Connect via Wi-Fi by IP", action: "wifi" });
    if (active) items.push({ label: "$(settings-gear) Connection mode", description: this.store.mode === "wifi" ? "Wi-Fi" : this.store.mode === "usb" ? "USB" : "Auto", action: "mode" });
    if (active) items.push({ label: "$(device-mobile) Preview frame", description: frames[this.store.model]?.[0] || "Automatic", action: "frame" });
    if (active) items.push({ label: "$(debug-disconnect) Disconnect", action: "disconnect" });
    if (this.store.saved.length) items.push({ label: "$(trash) Forget a saved device...", action: "forget" });
    const picked = await vscode.window.showQuickPick(items, { title: "xtool: Devices", placeHolder: "Choose an iPhone to open Live Preview" });
    if (!picked) return;
    if (picked.action === "wifi") return this.connectWifi();
    if (picked.action === "frame" && active) {
      const choice = await vscode.window.showQuickPick([
        { label: "Automatic", id: "" },
        ...Object.entries(frames).filter(([id]) => id !== "iPhone19,7")
          .map(([id, frame]) => ({ label: "iPhone " + frame[0], id }))
      ], { title: "Preview frame for " + active.name });
      if (choice && active === this.store.activeDevice) this.store.chooseFrame(choice.id);
      return;
    }
    if (picked.action === "mode" && active) {
      const mode = await vscode.window.showQuickPick([
        { label: "Auto", description: "Prefer USB, then Wi-Fi", value: "auto" as const },
        { label: "USB", description: "Cable only", value: "usb" as const },
        { label: "Wi-Fi", description: active.address || "Wireless only", value: "wifi" as const }
      ], { title: active.name + " - Connection mode" });
      if (mode && active === this.store.activeDevice) {
        this.store.setMode(mode.value);
        await this.previewController.show();
      }
      return;
    }
    if (picked.action === "disconnect") return this.store.disconnect();
    if (picked.action === "forget") {
      const row = await vscode.window.showQuickPick(this.store.saved.map(device => ({
        label: device.name, description: device.address, detail: device.udid, device
      })), { title: "Forget device in xtool (keeps Apple pairing)", placeHolder: "Select a device to remove from saved devices" });
      if (row) await this.store.forget(row.device.udid);
      return;
    }
    if (picked.device) {
      if (picked.device.udid !== this.store.activeDevice?.udid) return this.selectSaved(picked.device.udid);
      await this.previewController.show();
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
    const selected = this.store.activeDevice;
    const mode = this.store.mode;
    await this.sidebarController.refreshDevices();
    if (selected !== this.store.activeDevice || mode !== this.store.mode) return;
    if (!this.store.runRoute) {
      await vscode.commands.executeCommand("xtool.sidebarView.focus");
      return;
    }
    const route = this.store.runRoute === "USB" ? "--usb" : "--network";
    this.binary.runInTerminal(["dev", "run", "--live", "-u", selected.udid, route]);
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

export async function activate(context: vscode.ExtensionContext): Promise<void> {
  app = new XtoolExtensionApplication(context.extensionUri, context.globalState);
  await app.register(context.globalStorageUri);
  context.subscriptions.push(app);
}

export function deactivate(): void {
  app?.dispose();
  app = undefined;
}
