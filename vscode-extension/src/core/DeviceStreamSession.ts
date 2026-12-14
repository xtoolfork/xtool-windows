import * as vscode from "vscode";
import * as cp from "child_process";
import * as fs from "fs";
import * as os from "os";
import * as path from "path";
import * as readline from "readline";
import { DeviceDiscoveryService } from "./DeviceDiscoveryService";
import { ConnectionStore } from "./ConnectionStore";
import { LocalFrameRelayServer } from "./LocalFrameRelayServer";
import { DeviceErrorFormatter } from "./models";
import { XtoolBinary } from "./XtoolBinary";

export class DeviceStreamSession implements vscode.Disposable {
  private streamProcess: cp.ChildProcessWithoutNullStreams | undefined;
  private reconnectTimer: NodeJS.Timeout | undefined;
  private generation = 0;
  private monitor?: NodeJS.Timeout;
  private route?: string;

  private get addressArgs(): string[] {
    const ip = this.store.activeDevice?.address;
    return ip && this.store.mode !== "usb" ? ["--address", ip] : [];
  }

  private get cliFlags(): string[] {
    if (this.store.mode !== "auto") return [...this.store.flags, ...this.addressArgs];
    return this.route === "USB" ? ["--usb"] : this.route === "Wi-Fi" ? ["--network", ...this.addressArgs] : [];
  }

  private watchRoute(udid: string): void {
    const generation = this.generation;
    const discovery = new DeviceDiscoveryService(this.binary);
    const check = async () => {
      const devices = await discovery.discoverDevices();
      if (generation !== this.generation) return;
      const available = devices.find(d => d.udid === udid)?.transport.split(" + ");
      const preferred = available?.includes("usb") ? "USB" : available?.includes("wi-fi") ? "Wi-Fi" : undefined;
      if (preferred && this.route && preferred !== this.route) {
        this.restart();
        return;
      }
      this.monitor = setTimeout(check, 4000);
    };
    this.monitor = setTimeout(check, 4000);
  }

  private fallbackRunning = false;
  private paused = false;
  private activeUdid: string | undefined;
  private hadVideo = false;
  private consecutiveFailures = 0;
  private usingNativeHevcMirror = false;
  private readonly tempFramePath: string;
  private readonly extensionRoot: string;

  public constructor(
    extensionUri: vscode.Uri,
    private readonly binary: XtoolBinary,
    private readonly store: ConnectionStore,
    private readonly relay: LocalFrameRelayServer
  ) {
    this.extensionRoot = extensionUri.fsPath;
    this.tempFramePath = path.join(os.tmpdir(), `xtool_live_${process.pid}.png`);
    this.relay.onTouchCommand((line) => this.handleTouchLine(line));
  }

  public start(udid: string): void {
    this.stop();
    this.hadVideo = false;
    this.activeUdid = udid;
    this.consecutiveFailures = 0;

    if (this.store.mode === "auto") this.watchRoute(udid);
    const mirrorExe = this.resolveNativeMirrorExe();
    if (mirrorExe) {
      this.spawnNativeHevcMirror(mirrorExe, udid);
    } else {
      this.spawnCliControlStream(udid);
    }
  }

  public restart(): void {
    const dev = this.store.activeDevice;
    if (!dev) {
      return;
    }
    this.store.markConnecting("Reconnecting...");
    // PreviewPanelController restarts the session on the connecting transition.
  }

  public setPaused(paused: boolean): void {
    this.paused = paused;
  }

  private awaitFirstFrame(proc: cp.ChildProcessWithoutNullStreams, onTimeout: () => void): () => void {
    const timer = setTimeout(() => {
      if (this.streamProcess !== proc) return;
      this.streamProcess = undefined;
      proc.kill();
      onTimeout();
    }, 12000);
    const cancel = () => clearTimeout(timer);
    proc.once("exit", cancel);
    proc.once("error", cancel);
    return cancel;
  }

  private resolveNativeMirrorExe(): string | null {
    const bundled = path.join(this.extensionRoot, "bin", "xtool-mirror.exe");
    if (fs.existsSync(bundled)) {
      return bundled;
    }
    return null;
  }

  private resolveFfmpegPath(): string {
    // Check PATH first; fall back to WinGet Gyan.FFmpeg location on Windows if VS Code PATH isn't refreshed
    const localAppData = process.env.LOCALAPPDATA;
    if (localAppData) {
      const wingetRoot = path.join(localAppData, "Microsoft", "WinGet", "Packages");
      if (fs.existsSync(wingetRoot)) {
        try {
          for (const entry of fs.readdirSync(wingetRoot)) {
            if (entry.startsWith("Gyan.FFmpeg")) {
              const pkgDir = path.join(wingetRoot, entry);
              for (const sub of fs.readdirSync(pkgDir)) {
                const candidate = path.join(pkgDir, sub, "bin", "ffmpeg.exe");
                if (fs.existsSync(candidate)) {
                  return candidate;
                }
              }
            }
          }
        } catch {}
      }
    }
    return "ffmpeg";
  }

  /**
   * 60 FPS Hardware HEVC CoreDevice DisplayService engine (`xtool-mirror.exe`).
   * Emits `[u32 BE length][raw JPEG bytes]` frames directly on stdout and accepts
   * real-time 60Hz `down / move / up / tap` HID reports on stdin.
   */
  private spawnNativeHevcMirror(mirrorExe: string, udid: string): void {
    this.usingNativeHevcMirror = true;
    let receivedFrame = false;
    let stderrBuf = "";

    try {
      const ffmpegPath = this.resolveFfmpegPath();
      const proc = cp.spawn(
        mirrorExe,
        ["--udid", udid, "--transport", this.store.mode, ...this.addressArgs, "--ffmpeg", ffmpegPath, "--width", "0"],
        { stdio: ["pipe", "pipe", "pipe"] }
      );
      this.streamProcess = proc;
      proc.stdin.on("error", () => {
        if (this.streamProcess === proc) proc.kill();
      });

      const cancelTimeout = this.awaitFirstFrame(proc, () => {
        if (this.hadVideo && this.consecutiveFailures < 3) {
          this.handleFailure(udid, "Waiting for iPhone", () => this.spawnNativeHevcMirror(mirrorExe, udid));
          return;
        }
        this.store.markReconnecting("No video after 12s. Starting backup stream...");
        void this.spawnCliControlStream(udid);
      });
      proc.stderr.on("data", (chunk: Buffer) => {
        if (this.streamProcess !== proc) return;
        const text = chunk.toString();
        stderrBuf = (stderrBuf + text).slice(-4096);
        const model = stderrBuf.match(/MODEL ((?:iPhone|iPad)\d+,\d+)\r?\n/)?.[1];
        if (model) this.store.setModel(model);
        const route = stderrBuf.match(/TRANSPORT (USB|Wi-Fi)/)?.[1];
        if (route && route !== this.route) {
          this.route = route;
          if (receivedFrame) this.store.markConnected(route);
          else this.store.reportProgress(route + " tunnel open. Waiting for video...");
        }
      });

      // Copy each chunk once, even for large full-resolution JPEGs.
      const header = Buffer.alloc(4);
      let offset = 0;
      let frame: Buffer | undefined;
      proc.stdout.on("data", (chunk: Buffer) => {
        if (this.streamProcess !== proc) return;
        let pos = 0;
        while (pos < chunk.length) {
          const target = frame ?? header;
          const count = chunk.copy(target, offset, pos, pos + target.length - offset);
          pos += count;
          offset += count;
          if (offset < target.length) break;
          offset = 0;
          if (!frame) {
            const size = header.readUInt32BE(0);
            if (!size || size > 16000000) {
              proc.kill();
              return;
            }
            frame = Buffer.allocUnsafe(size);
            continue;
          }
          const jpeg = frame;
          frame = undefined;

          if (!receivedFrame) {
            cancelTimeout();
            this.hadVideo = true;
            receivedFrame = true;
            this.consecutiveFailures = 0;
            this.store.markConnected(this.route);
          }
          if (!this.paused) {
            this.relay.broadcastBinaryFrame(jpeg);
          }
        }
      });

      proc.once("error", err => {
        if (this.streamProcess === proc) this.store.markError(err.message);
      });
      proc.on("exit", (code) => {
        if (this.streamProcess !== proc) {
          return;
        }
        this.streamProcess = undefined;
        if (this.activeUdid !== udid) {
          return;
        }

        // If ffmpeg is missing or HEVC negotiation unsupported on older iOS, fall back cleanly to `xtool control stream`
        if (!receivedFrame && /spawn ffmpeg|DisplayService/i.test(stderrBuf)) {
          this.spawnCliControlStream(udid);
          return;
        }

        this.handleFailure(udid, stderrBuf || `Mirror exited (${code})`, () => {
          this.spawnNativeHevcMirror(mirrorExe, udid);
        });
      });
    } catch {
      this.spawnCliControlStream(udid);
    }
  }

  private async spawnCliControlStream(udid: string): Promise<void> {
    if (this.store.mode === "auto") {
      const generation = this.generation;
      const devices = await new DeviceDiscoveryService(this.binary).discoverDevices();
      if (generation !== this.generation) return;
      const available = devices.find(d => d.udid === udid)?.transport.split(" + ");
      if (available?.includes("usb")) this.route = "USB";
      else if (available?.includes("wi-fi") || this.addressArgs.length) this.route = "Wi-Fi";
      else {
        this.handleFailure(udid, "Device unavailable", () => void this.spawnCliControlStream(udid));
        return;
      }
    }
    this.usingNativeHevcMirror = false;
    let receivedFrame = false;
    let stderrBuffer = "";

    try {
      const flags = this.cliFlags;
      this.route = flags.includes("--usb") ? "USB" : flags.includes("--network") ? "Wi-Fi" : undefined;
      const proc = this.binary.spawn(["control", "stream", "-u", udid, ...flags, "--interval-ms", "0"]);
      this.streamProcess = proc;
      proc.stdin.on("error", () => {
        if (this.streamProcess === proc) proc.kill();
      });

      proc.stderr.on("data", (chunk: Buffer) => {
        stderrBuffer = (stderrBuffer + chunk.toString()).slice(-4096);
      });

      const cancelTimeout = this.awaitFirstFrame(proc, () => {
        if (this.hadVideo) {
          const mirror = this.resolveNativeMirrorExe();
          this.handleFailure(udid, "Waiting for iPhone", () => mirror
            ? this.spawnNativeHevcMirror(mirror, udid) : void this.spawnCliControlStream(udid));
        } else this.store.markError("No video from backup stream. Unlock iPhone and retry.");
      });
      const reader = readline.createInterface({ input: proc.stdout });
      reader.on("line", (line: string) => {
        if (this.streamProcess !== proc) return;
        if (line.startsWith("FRAME ") && line.slice(6).trim()) {
          if (!receivedFrame) cancelTimeout();
          this.hadVideo = true;
          receivedFrame = true;
          this.consecutiveFailures = 0;
          this.store.markConnected(this.route);
          if (this.paused) {
            return;
          }
          const b64 = line.slice(6).trim();
          if (b64.length > 0) {
            this.relay.broadcastBinaryFrame(Buffer.from(b64, "base64"));
          }
        }
      });

      proc.once("error", err => {
        if (this.streamProcess === proc) this.store.markError(err.message);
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
          this.spawnCliControlStream(udid);
        });
      });
    } catch (err: any) {
      this.store.markError(DeviceErrorFormatter.format(err?.message || "Failed to launch xtool"));
    }
  }

  private startFallbackPump(udid: string): void {
    const generation = this.generation;
    this.fallbackRunning = true;
    const pump = async () => {
      if (generation !== this.generation || !this.fallbackRunning || this.activeUdid !== udid) {
        return;
      }
      if (this.paused) {
        this.reconnectTimer = setTimeout(pump, 300);
        return;
      }
      try {
        await this.binary.exec(["control", "screenshot", "-u", udid, ...this.cliFlags, "-o", this.tempFramePath], 10000);
        if (generation !== this.generation || !this.fallbackRunning || this.activeUdid !== udid) {
          return;
        }
        this.consecutiveFailures = 0;
        this.store.markConnected(this.route);
        this.relay.broadcastBinaryFrame(fs.readFileSync(this.tempFramePath));
        setImmediate(pump);
      } catch (err: any) {
        if (generation !== this.generation || !this.fallbackRunning || this.activeUdid !== udid) {
          return;
        }
        this.handleFailure(udid, err?.message || "Screenshot failed", pump);
      }
    };
    void pump();
  }

  private startPoint?: number[];

  private handleTouchLine(line: string): void {
    const dev = this.store.activeDevice;
    if (!dev || this.store.snapshot.phase !== "connected") {
      return;
    }

    if (this.usingNativeHevcMirror && this.streamProcess && this.streamProcess.stdin.writable) {
      this.streamProcess.stdin.write(`${line}\n`);
      return;
    }

    // Translate tap/swipe for CLI fallback
    let parts = line.split(/\s+/);
    if (parts[0] === "down") {
      this.startPoint = parts.slice(1, 3).map(Number);
      return;
    }
    if (parts[0] === "up" && this.startPoint) {
      const [x, y] = this.startPoint;
      this.startPoint = undefined;
      parts = Math.hypot(Number(parts[1])-x, Number(parts[2])-y) < 0.005
        ? ["tap", String(x), String(y)]
        : ["swipe", String(x), String(y), parts[1], parts[2]];
    }
    if (parts[0] === "tap" && parts.length >= 3) {
      if (this.streamProcess && this.streamProcess.stdin.writable) {
        this.streamProcess.stdin.write(`tap ${parts[1]} ${parts[2]}\n`);
      } else {
        this.binary.exec(["control", "tap", "-u", dev.udid, ...this.cliFlags, parts[1], parts[2]], 8000).catch(() => {});
      }
    } else if (parts[0] === "swipe" && parts.length >= 5) {
      if (this.streamProcess && this.streamProcess.stdin.writable) {
        this.streamProcess.stdin.write(`swipe ${parts.slice(1, 5).join(" ")}\n`);
      } else {
        this.binary.exec(["control", "swipe", "-u", dev.udid, ...this.cliFlags, ...parts.slice(1, 5)], 8000).catch(() => {});
      }
    }
  }

  private handleFailure(udid: string, rawMessage: string, retryCallback: () => void): void {
    this.consecutiveFailures++;
    const formatted = DeviceErrorFormatter.format(rawMessage);
    if (!this.hadVideo && this.consecutiveFailures >= 3) {
      this.fallbackRunning = false;
      this.store.markError(formatted);
      return;
    }
    this.store.markReconnecting(formatted);
    this.reconnectTimer = setTimeout(() => {
      if (this.activeUdid === udid) {
        retryCallback();
      }
    }, Math.min(12000, 1000 * 2 ** Math.min(4, this.consecutiveFailures - 1)));
  }

  public stop(): void {
    this.startPoint = undefined;
    this.generation++;
    clearTimeout(this.monitor);
    this.route = undefined;
    this.activeUdid = undefined;
    this.fallbackRunning = false;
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

  public dispose(): void {
    this.stop();
    try {
      if (fs.existsSync(this.tempFramePath)) {
        fs.unlinkSync(this.tempFramePath);
      }
    } catch {}
  }
}
