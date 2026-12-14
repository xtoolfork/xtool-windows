import * as vscode from "vscode";
import { ConnectionStore } from "../core/ConnectionStore";
import { DeviceStreamSession } from "../core/DeviceStreamSession";
import { LocalFrameRelayServer } from "../core/LocalFrameRelayServer";
import { ConnectionSnapshot } from "../core/models";
import { XtoolBinary } from "../core/XtoolBinary";
import { PreviewTemplate } from "./templates/PreviewTemplate";

export class PreviewPanelController implements vscode.Disposable {
  private panel: vscode.WebviewPanel | undefined;
  private session: DeviceStreamSession | undefined;
  private readonly relay = new LocalFrameRelayServer();
  private panelDisposables: vscode.Disposable[] = [];
  private sessionId = 0;
  private activeUdid: string | undefined;
  private readonly storeSubscription: vscode.Disposable;

  public constructor(
    private readonly extensionUri: vscode.Uri,
    private readonly binary: XtoolBinary,
    private readonly store: ConnectionStore,
    private readonly template: PreviewTemplate = new PreviewTemplate()
  ) {
    this.storeSubscription = this.store.onDidChange((snap) => this.handleSnapshotChange(snap));
  }

  public async show(): Promise<void> {
    if (this.panel) {
      if (this.store.snapshot.phase === "error") this.session?.restart();
      this.panel.reveal(vscode.ViewColumn.Beside);
      return;
    }

    const wsPort = await this.relay.start();

    this.panel = vscode.window.createWebviewPanel(
      "xtoolLivePreview",
      this.store.activeDevice?.name || "Preview",
      vscode.ViewColumn.Beside,
      { enableScripts: true, retainContextWhenHidden: true }
    );

    this.panel.webview.html = this.template.render(wsPort);
    this.session = new DeviceStreamSession(this.extensionUri, this.binary, this.store, this.relay);

    this.panelDisposables.push(
      this.panel.onDidDispose(() => this.closePanel()),
      this.panel.onDidChangeViewState((e) => {
        this.session?.setPaused(!e.webviewPanel.visible);
      }),
      this.panel.webview.onDidReceiveMessage((msg) => this.handleWebviewMessage(msg))
    );

    this.syncCurrentSnapshot();
  }

  private syncCurrentSnapshot(): void {
    const snap = this.store.snapshot;
    this.pushStateToWebview(snap);
    const udid = snap.device?.udid;
    this.sessionId = this.store.sessionId;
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
    if (newUdid !== this.activeUdid || this.sessionId !== this.store.sessionId) {
      this.sessionId = this.store.sessionId;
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
      snapshot: { ...snap.toJSON(), sessionId: this.store.sessionId, model: this.store.model, runRoute: this.store.runRoute }
    });
  }

  private handleWebviewMessage(msg: any): void {
    switch (msg.command) {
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
    this.store.disconnect();
  }

  public dispose(): void {
    this.storeSubscription.dispose();
    this.closePanel();
    this.relay.dispose();
  }
}
