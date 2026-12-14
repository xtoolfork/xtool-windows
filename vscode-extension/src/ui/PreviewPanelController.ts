import * as vscode from "vscode";
import { ConnectionStore } from "../core/ConnectionStore";
import { DeviceStreamSession } from "../core/DeviceStreamSession";
import { ConnectionSnapshot } from "../core/models";
import { XtoolBinary } from "../core/XtoolBinary";
import { PreviewTemplate } from "./templates/PreviewTemplate";

export class PreviewPanelController implements vscode.Disposable {
  private panel: vscode.WebviewPanel | undefined;
  private session: DeviceStreamSession | undefined;
  private panelDisposables: vscode.Disposable[] = [];
  private activeUdid: string | undefined;
  private readonly storeSubscription: vscode.Disposable;

  public constructor(
    private readonly binary: XtoolBinary,
    private readonly store: ConnectionStore,
    private readonly template: PreviewTemplate = new PreviewTemplate()
  ) {
    this.storeSubscription = this.store.onDidChange((snap) => this.handleSnapshotChange(snap));
  }

  public show(): void {
    if (this.panel) {
      this.panel.reveal(vscode.ViewColumn.Beside);
      return;
    }

    this.panel = vscode.window.createWebviewPanel(
      "xtoolLivePreview",
      this.store.activeDevice?.name || "Preview",
      vscode.ViewColumn.Beside,
      { enableScripts: true, retainContextWhenHidden: true }
    );

    this.panel.webview.html = this.template.render();
    this.session = new DeviceStreamSession(this.binary, this.store);

    this.panelDisposables.push(
      this.panel.onDidDispose(() => this.closePanel()),
      this.panel.onDidChangeViewState((e) => {
        this.session?.setPaused(!e.webviewPanel.visible);
      }),
      this.panel.webview.onDidReceiveMessage((msg) => this.handleWebviewMessage(msg)),
      this.session.onDidReceiveFrame((dataUrl) => {
        this.panel?.webview.postMessage({ type: "frame", dataUrl });
      })
    );

    this.syncCurrentSnapshot();
  }

  private syncCurrentSnapshot(): void {
    const snap = this.store.snapshot;
    this.pushStateToWebview(snap);
    const udid = snap.device?.udid;
    this.activeUdid = udid;
    if (udid) {
      this.session?.start(udid);
    }
  }

  private handleSnapshotChange(snap: ConnectionSnapshot): void {
    if (!this.panel) {
      return;
    }
    this.panel.title = snap.device ? snap.device.name : "Preview";
    this.pushStateToWebview(snap);

    const newUdid = snap.device?.udid;
    if (newUdid !== this.activeUdid) {
      this.activeUdid = newUdid;
      this.session?.stop();
      if (newUdid) {
        this.session?.start(newUdid);
      }
    }
  }

  private pushStateToWebview(snap: ConnectionSnapshot): void {
    this.panel?.webview.postMessage({
      type: "state",
      snapshot: snap.toJSON()
    });
  }

  private handleWebviewMessage(msg: any): void {
    switch (msg.command) {
      case "frameAck":
        this.session?.acknowledgeFrame();
        break;
      case "connect":
        void vscode.commands.executeCommand("xtool.connectDevice");
        break;
      case "retry":
        if (this.store.activeDevice) {
          this.session?.restart();
        } else {
          void vscode.commands.executeCommand("xtool.connectDevice");
        }
        break;
      case "runLive":
        void vscode.commands.executeCommand("xtool.devLive");
        break;
      case "tap":
        this.session?.sendTap(Number(msg.x), Number(msg.y));
        break;
      case "swipe":
        this.session?.sendSwipe(
          Number(msg.x1),
          Number(msg.y1),
          Number(msg.x2),
          Number(msg.y2)
        );
        break;
    }
  }

  private closePanel(): void {
    this.activeUdid = undefined;
    this.session?.dispose();
    this.session = undefined;
    while (this.panelDisposables.length) {
      this.panelDisposables.pop()?.dispose();
    }
    this.panel = undefined;
  }

  public dispose(): void {
    this.storeSubscription.dispose();
    this.closePanel();
  }
}
