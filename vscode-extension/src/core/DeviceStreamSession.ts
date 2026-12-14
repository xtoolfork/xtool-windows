import * as vscode from "vscode";
import * as cp from "child_process";
import * as fs from "fs";
import * as os from "os";
import * as path from "path";
import * as readline from "readline";
import { ConnectionStore } from "./ConnectionStore";
import { DeviceErrorFormatter } from "./models";
import { XtoolBinary } from "./XtoolBinary";

export class DeviceStreamSession implements vscode.Disposable {
  private streamProcess: cp.ChildProcessWithoutNullStreams | undefined;
  private reconnectTimer: NodeJS.Timeout | undefined;
  private fallbackRunning = false;
  private consumerBusy = false;
  private paused = false;
  private activeUdid: string | undefined;
  private consecutiveFailures = 0;
  private readonly tempFramePath: string;
  private readonly frameEmitter = new vscode.EventEmitter<string>();

  public readonly onDidReceiveFrame = this.frameEmitter.event;

  public constructor(
    private readonly binary: XtoolBinary,
    private readonly store: ConnectionStore
  ) {
    this.tempFramePath = path.join(os.tmpdir(), `xtool_live_${process.pid}.png`);
  }

  public start(udid: string): void {
    this.stop();
    this.activeUdid = udid;
    this.consumerBusy = false;
    this.consecutiveFailures = 0;
    this.spawnPersistentStream(udid);
  }

  public restart(): void {
    const dev = this.store.activeDevice;
    if (!dev) {
      return;
    }
    this.store.markConnecting("Reconnecting...");
    this.start(dev.udid);
  }

  public setPaused(paused: boolean): void {
    this.paused = paused;
  }

  public acknowledgeFrame(): void {
    this.consumerBusy = false;
  }

  public sendTap(x: number, y: number): void {
    const dev = this.store.activeDevice;
    if (!dev) {
      return;
    }
    const fx = x.toFixed(4);
    const fy = y.toFixed(4);
    if (this.streamProcess && this.streamProcess.stdin.writable) {
      this.streamProcess.stdin.write(`tap ${fx} ${fy}\n`);
      return;
    }
    this.binary.exec(["control", "tap", "-u", dev.udid, fx, fy], 8000).catch(() => {});
  }

  public sendSwipe(x1: number, y1: number, x2: number, y2: number): void {
    const dev = this.store.activeDevice;
    if (!dev) {
      return;
    }
    const coords = [x1, y1, x2, y2].map((n) => n.toFixed(4));
    if (this.streamProcess && this.streamProcess.stdin.writable) {
      this.streamProcess.stdin.write(`swipe ${coords.join(" ")}\n`);
      return;
    }
    this.binary.exec(["control", "swipe", "-u", dev.udid, ...coords], 8000).catch(() => {});
  }

  public stop(): void {
    this.activeUdid = undefined;
    this.fallbackRunning = false;
    this.consumerBusy = false;
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = undefined;
    }
    if (this.streamProcess) {
      const proc = this.streamProcess;
      this.streamProcess = undefined;
      try {
        proc.kill();
      } catch {}
    }
  }

  private spawnPersistentStream(udid: string): void {
    let receivedFrame = false;
    let stderrBuffer = "";

    try {
      const proc = this.binary.spawn(["control", "stream", "-u", udid, "--interval-ms", "0"]);
      this.streamProcess = proc;

      proc.stderr.on("data", (chunk: Buffer) => {
        stderrBuffer += chunk.toString();
      });

      const reader = readline.createInterface({ input: proc.stdout });
      reader.on("line", (line: string) => {
        if (line === "READY") {
          this.consecutiveFailures = 0;
          this.store.markConnected();
          return;
        }
        if (line.startsWith("FRAME ")) {
          receivedFrame = true;
          this.consecutiveFailures = 0;
          this.store.markConnected();
          if (this.consumerBusy || this.paused) {
            return;
          }
          const base64 = line.slice(6).trim();
          if (base64.length > 0) {
            this.consumerBusy = true;
            this.frameEmitter.fire(`data:image/png;base64,${base64}`);
          }
        }
      });

      proc.on("exit", (code) => {
        reader.close();
        if (this.streamProcess !== proc) {
          return;
        }
        this.streamProcess = undefined;
        if (this.activeUdid !== udid) {
          return;
        }

        if (!receivedFrame && /Unknown subcommand|unexpected argument|stream/i.test(stderrBuffer)) {
          this.startFallbackPump(udid);
          return;
        }

        this.handleFailure(udid, stderrBuffer || `Stream exited (${code})`, () => {
          this.spawnPersistentStream(udid);
        });
      });
    } catch (err: any) {
      this.store.markError(DeviceErrorFormatter.format(err?.message || "Failed to launch xtool"));
    }
  }

  private startFallbackPump(udid: string): void {
    this.fallbackRunning = true;
    const pump = async () => {
      if (!this.fallbackRunning || this.activeUdid !== udid) {
        return;
      }
      if (this.paused) {
        this.reconnectTimer = setTimeout(pump, 300);
        return;
      }
      try {
        await this.binary.exec(["control", "screenshot", "-u", udid, "-o", this.tempFramePath], 10000);
        if (!this.fallbackRunning || this.activeUdid !== udid) {
          return;
        }
        this.consecutiveFailures = 0;
        this.store.markConnected();
        if (!this.consumerBusy) {
          const base64 = fs.readFileSync(this.tempFramePath).toString("base64");
          this.consumerBusy = true;
          this.frameEmitter.fire(`data:image/png;base64,${base64}`);
        }
        setImmediate(pump);
      } catch (err: any) {
        if (!this.fallbackRunning || this.activeUdid !== udid) {
          return;
        }
        this.handleFailure(udid, err?.message || "Screenshot failed", pump);
      }
    };
    void pump();
  }

  private handleFailure(udid: string, rawMessage: string, retryCallback: () => void): void {
    this.consecutiveFailures++;
    const formatted = DeviceErrorFormatter.format(rawMessage);
    if (this.consecutiveFailures >= 3) {
      this.fallbackRunning = false;
      this.store.markError(formatted);
      return;
    }
    this.store.markReconnecting(formatted);
    this.reconnectTimer = setTimeout(() => {
      if (this.activeUdid === udid) {
        retryCallback();
      }
    }, 2000);
  }

  public dispose(): void {
    this.stop();
    this.frameEmitter.dispose();
    try {
      if (fs.existsSync(this.tempFramePath)) {
        fs.unlinkSync(this.tempFramePath);
      }
    } catch {}
  }
}
