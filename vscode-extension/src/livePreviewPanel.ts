import * as vscode from "vscode";
import * as cp from "child_process";
import * as fs from "fs";
import * as os from "os";
import * as path from "path";
import * as readline from "readline";
import { DeviceState, formatDeviceError, getXtoolExe } from "./deviceManager";

export class LivePreviewPanel {
  public static currentPanel: LivePreviewPanel | undefined;
  private readonly panel: vscode.WebviewPanel;
  private readonly deviceState: DeviceState;
  private disposables: vscode.Disposable[] = [];
  private streamProc: cp.ChildProcessWithoutNullStreams | undefined;
  private reconnectTimer: NodeJS.Timeout | undefined;
  private fallbackActive = false;
  private captureInFlight = false;
  private webviewBusy = false;
  private activeUdid: string | undefined;
  private consecutiveErrors = 0;
  private readonly tmpPngPath: string;

  public static createOrShow(_extensionUri: vscode.Uri, deviceState: DeviceState) {
    const column = vscode.ViewColumn.Beside;
    if (LivePreviewPanel.currentPanel) {
      LivePreviewPanel.currentPanel.panel.reveal(column);
      return;
    }

    const panel = vscode.window.createWebviewPanel(
      "xtoolLivePreview",
      "Preview",
      column,
      { enableScripts: true, retainContextWhenHidden: true }
    );

    LivePreviewPanel.currentPanel = new LivePreviewPanel(panel, deviceState);
  }

  private constructor(panel: vscode.WebviewPanel, deviceState: DeviceState) {
    this.panel = panel;
    this.deviceState = deviceState;
    this.tmpPngPath = path.join(os.tmpdir(), `xtool_live_${process.pid}.png`);

    this.panel.onDidDispose(() => this.dispose(), null, this.disposables);
    this.panel.webview.html = this.buildHtml();

    this.panel.webview.onDidReceiveMessage(
      (msg) => this.onMessage(msg),
      null,
      this.disposables
    );

    this.deviceState.onDidChange(
      (snap) => {
        this.panel.title = snap.device ? snap.device.name : "Preview";
        this.panel.webview.postMessage({ type: "state", snapshot: snap });
        const newUdid = snap.device?.udid;
        if (newUdid !== this.activeUdid) {
          this.activeUdid = newUdid;
          this.stopStream();
          if (newUdid) {
            this.startStream(newUdid);
          }
        }
      },
      null,
      this.disposables
    );

    // Push initial state & start stream if device already selected
    const snap = this.deviceState.snapshot;
    this.panel.title = snap.device ? snap.device.name : "Preview";
    this.panel.webview.postMessage({ type: "state", snapshot: snap });
    if (snap.device) {
      this.activeUdid = snap.device.udid;
      this.startStream(snap.device.udid);
    }
  }

  private onMessage(msg: any) {
    if (msg.command === "frameAck") {
      this.webviewBusy = false;
      return;
    }
    if (msg.command === "connect") {
      vscode.commands.executeCommand("xtool.connectDevice");
      return;
    }
    if (msg.command === "retry") {
      const dev = this.deviceState.current;
      if (dev) {
        this.consecutiveErrors = 0;
        this.deviceState.setPhase("connecting", "Reconnecting...");
        this.stopStream();
        this.startStream(dev.udid);
      } else {
        vscode.commands.executeCommand("xtool.connectDevice");
      }
      return;
    }
    if (msg.command === "runLive") {
      vscode.commands.executeCommand("xtool.devLive");
      return;
    }

    const dev = this.deviceState.current;
    if (!dev) return;

    if (msg.command === "tap") {
      const x = Number(msg.x).toFixed(4);
      const y = Number(msg.y).toFixed(4);
      if (this.streamProc && this.streamProc.stdin.writable) {
        this.streamProc.stdin.write(`tap ${x} ${y}\n`);
      } else {
        this.execFallbackInput(["control", "tap", "-u", dev.udid, x, y]);
      }
    } else if (msg.command === "swipe") {
      const x1 = Number(msg.x1).toFixed(4);
      const y1 = Number(msg.y1).toFixed(4);
      const x2 = Number(msg.x2).toFixed(4);
      const y2 = Number(msg.y2).toFixed(4);
      if (this.streamProc && this.streamProc.stdin.writable) {
        this.streamProc.stdin.write(`swipe ${x1} ${y1} ${x2} ${y2}\n`);
      } else {
        this.execFallbackInput(["control", "swipe", "-u", dev.udid, x1, y1, x2, y2]);
      }
    }
  }

  private startStream(udid: string) {
    this.stopStream();
    this.webviewBusy = false;
    let gotAnyFrame = false;
    let stderrBuf = "";

    try {
      // Zero-delay persistent CoreDevice stream (--interval-ms 0 = maximum USB FPS!)
      const proc = cp.spawn(getXtoolExe(), ["control", "stream", "-u", udid, "--interval-ms", "0"], {
        stdio: ["pipe", "pipe", "pipe"]
      });
      this.streamProc = proc;

      proc.stderr.on("data", (chunk) => {
        stderrBuf += chunk.toString();
      });

      const rl = readline.createInterface({ input: proc.stdout });
      rl.on("line", (line) => {
        if (line === "READY") {
          this.consecutiveErrors = 0;
          this.deviceState.setPhase("connected", "Connected");
          return;
        }
        if (line.startsWith("FRAME ")) {
          gotAnyFrame = true;
          this.consecutiveErrors = 0;
          if (this.deviceState.snapshot.phase !== "connected") {
            this.deviceState.setPhase("connected", "Connected");
          }
          // Frame-dropping: skip pushing to Webview if GPU is still presenting previous frame (zero lag buildup!)
          if (this.webviewBusy || !this.panel.visible) {
            return;
          }
          const b64 = line.slice(6).trim();
          if (b64.length > 0) {
            this.webviewBusy = true;
            this.panel.webview.postMessage({
              type: "frame",
              dataUrl: `data:image/png;base64,${b64}`
            });
          }
        }
      });

      proc.on("exit", (code) => {
        rl.close();
        if (this.streamProc !== proc) return;
        this.streamProc = undefined;

        if (this.deviceState.current?.udid !== udid) return;

        // If `control stream` subcommand isn't in xtool.exe yet, seamlessly use fast back-to-back fallback
        if (!gotAnyFrame && /Unknown subcommand|unexpected argument|stream/i.test(stderrBuf)) {
          this.startBackToBackFallback(udid);
          return;
        }

        this.consecutiveErrors++;
        const reason = formatDeviceError(stderrBuf || `Stream exited (${code})`);
        if (this.consecutiveErrors >= 3) {
          this.deviceState.setPhase("error", reason);
        } else {
          this.deviceState.setPhase("reconnecting", reason);
          this.reconnectTimer = setTimeout(() => {
            if (this.deviceState.current?.udid === udid) {
              this.startStream(udid);
            }
          }, 2000);
        }
      });
    } catch (e: any) {
      this.deviceState.setPhase("error", formatDeviceError(e?.message || "Failed to launch xtool"));
    }
  }

  private startBackToBackFallback(udid: string) {
    this.fallbackActive = true;
    const pump = () => {
      if (!this.fallbackActive || this.deviceState.current?.udid !== udid) return;
      if (!this.panel.visible) {
        this.reconnectTimer = setTimeout(pump, 300);
        return;
      }
      this.captureInFlight = true;
      cp.execFile(
        getXtoolExe(),
        ["control", "screenshot", "-u", udid, "-o", this.tmpPngPath],
        { timeout: 10000 },
        (err, _stdout, stderr) => {
          this.captureInFlight = false;
          if (!this.fallbackActive || this.deviceState.current?.udid !== udid) return;
          if (err) {
            this.consecutiveErrors++;
            const reason = formatDeviceError(stderr || err.message);
            if (this.consecutiveErrors >= 3) {
              this.deviceState.setPhase("error", reason);
              this.fallbackActive = false;
              return;
            }
            this.deviceState.setPhase("reconnecting", reason);
            this.reconnectTimer = setTimeout(pump, 1800);
            return;
          }
          this.consecutiveErrors = 0;
          this.deviceState.setPhase("connected", "Connected");
          try {
            if (!this.webviewBusy) {
              const b64 = fs.readFileSync(this.tmpPngPath).toString("base64");
              this.webviewBusy = true;
              this.panel.webview.postMessage({
                type: "frame",
                dataUrl: `data:image/png;base64,${b64}`
              });
            }
          } catch {}
          // Immediate back-to-back next capture without fixed sleep delay!
          setImmediate(pump);
        }
      );
    };
    pump();
  }

  private execFallbackInput(args: string[]) {
    cp.execFile(getXtoolExe(), args, { timeout: 8000 }, () => {});
  }

  private stopStream() {
    this.fallbackActive = false;
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = undefined;
    }
    if (this.streamProc) {
      const p = this.streamProc;
      this.streamProc = undefined;
      try {
        p.kill();
      } catch {}
    }
  }

  private buildHtml(): string {
    return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<style>
  * { box-sizing: border-box; user-select: none; }
  body {
    margin: 0;
    font-family: var(--vscode-font-family, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif);
    font-size: 12px;
    background: var(--vscode-editor-background);
    color: var(--vscode-foreground);
    display: flex;
    flex-direction: column;
    height: 100vh;
    overflow: hidden;
  }
  .header {
    height: 36px;
    padding: 0 12px;
    border-bottom: 1px solid var(--vscode-panel-border);
    display: none;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    flex-shrink: 0;
  }
  .state-pill {
    display: inline-flex;
    align-items: center;
    gap: 7px;
    font-size: 11px;
    color: var(--vscode-descriptionForeground);
    min-width: 0;
  }
  .dot {
    width: 7px;
    height: 7px;
    border-radius: 50%;
    flex-shrink: 0;
    background: var(--vscode-descriptionForeground);
  }
  .dot.connecting, .dot.reconnecting {
    background: var(--vscode-editorWarning-foreground, #cca700);
    animation: pulse 1.1s ease-in-out infinite;
  }
  .dot.connected {
    background: var(--vscode-testing-iconPassed, #73c991);
  }
  .dot.error {
    background: var(--vscode-errorForeground, #f14c4c);
  }
  @keyframes pulse {
    0%, 100% { opacity: 0.35; }
    50% { opacity: 1; }
  }
  .hdr-actions {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    flex-shrink: 0;
  }
  button {
    height: 24px;
    padding: 0 10px;
    border-radius: 3px;
    border: 1px solid transparent;
    background: var(--vscode-button-background);
    color: var(--vscode-button-foreground);
    font-family: inherit;
    font-size: 11px;
    cursor: pointer;
  }
  button:hover { background: var(--vscode-button-hoverBackground); }
  button.secondary {
    background: var(--vscode-button-secondaryBackground);
    color: var(--vscode-button-secondaryForeground);
  }
  button.secondary:hover { background: var(--vscode-button-secondaryHoverBackground); }
  .stage {
    flex: 1;
    display: flex;
    align-items: center;
    justify-content: center;
    padding: 20px 24px;
    overflow: hidden;
    position: relative;
  }
  .gate {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 10px;
    text-align: center;
    color: var(--vscode-descriptionForeground);
  }

  /* Precision Titanium iPhone Hardware Frame */
  .chassis-wrap {
    display: none;
    position: relative;
    align-items: center;
    justify-content: center;
  }
  .titanium-rim {
    position: relative;
    padding: 3px;
    border-radius: 50px;
    background: linear-gradient(145deg, #4a4a4f 0%, #262629 38%, #3c3c41 72%, #1d1d20 100%);
    box-shadow:
      0 22px 55px rgba(0, 0, 0, 0.48),
      0 2px 8px rgba(0, 0, 0, 0.28),
      inset 0 1px 0 rgba(255, 255, 255, 0.22);
  }
  .hw-btn {
    position: absolute;
    background: linear-gradient(180deg, #48484d, #252528);
    box-shadow: inset 0 1px 0 rgba(255,255,255,0.18);
  }
  .hw-action { left: -3px; top: 17%; width: 3px; height: 24px; border-radius: 2px 0 0 2px; }
  .hw-vol-up { left: -3px; top: 24%; width: 3px; height: 44px; border-radius: 2px 0 0 2px; }
  .hw-vol-dn { left: -3px; top: 33%; width: 3px; height: 44px; border-radius: 2px 0 0 2px; }
  .hw-power  { right: -3px; top: 26%; width: 3px; height: 64px; border-radius: 0 2px 2px 0; }
  .glass-bezel {
    padding: 9px;
    border-radius: 47px;
    background: #070708;
    box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.06);
    position: relative;
  }
  .earpiece {
    position: absolute;
    top: 4px;
    left: 50%;
    transform: translateX(-50%);
    width: 46px;
    height: 2.5px;
    border-radius: 2px;
    background: #17171a;
  }
  .oled {
    border-radius: 38px;
    overflow: hidden;
    background: #000000;
    position: relative;
    display: flex;
    align-items: center;
    justify-content: center;
  }
  .dynamic-island {
    position: absolute;
    top: 10px;
    left: 50%;
    transform: translateX(-50%);
    width: 27%;
    height: 24px;
    background: #000000;
    border-radius: 20px;
    pointer-events: none;
    z-index: 3;
    box-shadow: inset 0 0 0 0.5px rgba(255,255,255,0.06);
  }
  .dynamic-island::after {
    content: "";
    position: absolute;
    right: 7px;
    top: 50%;
    transform: translateY(-50%);
    width: 8px;
    height: 8px;
    border-radius: 50%;
    background: radial-gradient(circle at 35% 35%, #1d263b 0%, #090c14 70%);
  }
  canvas {
    display: none;
    cursor: pointer;
  }
  .overlay-state {
    position: absolute;
    inset: 0;
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 10px;
    padding: 24px;
    text-align: center;
    background: rgba(8, 8, 10, 0.82);
    color: #d1d1d6;
    font-size: 12px;
    z-index: 4;
  }
  .spinner {
    width: 18px;
    height: 18px;
    border: 2px solid rgba(255,255,255,0.18);
    border-top-color: #ffffff;
    border-radius: 50%;
    animation: spin 0.8s linear infinite;
  }
  @keyframes spin { to { transform: rotate(360deg); } }
</style>
</head>
<body>
  <div class="header" id="hdr">
    <div class="state-pill">
      <span class="dot" id="stateDot"></span>
      <span id="stateText" style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap"></span>
    </div>
    <div class="hdr-actions">
      <button class="secondary" id="retryHdrBtn" style="display:none">Retry</button>
      <button id="runBtn">Run Live</button>
    </div>
  </div>

  <div class="stage" id="stage">
    <div class="gate" id="gate">
      <div>Disconnected — select an iOS device to begin</div>
      <button id="connectBtn">Connect Device</button>
    </div>

    <div class="chassis-wrap" id="chassis">
      <div class="titanium-rim">
        <div class="hw-btn hw-action"></div>
        <div class="hw-btn hw-vol-up"></div>
        <div class="hw-btn hw-vol-dn"></div>
        <div class="hw-btn hw-power"></div>
        <div class="glass-bezel">
          <div class="earpiece"></div>
          <div class="oled" id="oled">
            <div class="dynamic-island" id="island" style="display:none"></div>
            <canvas id="screenCanvas"></canvas>
            <div class="overlay-state" id="overlay">
              <div class="spinner" id="ovSpin"></div>
              <div id="ovText">Connecting...</div>
              <button id="ovRetryBtn" style="display:none">Retry Connection</button>
            </div>
          </div>
        </div>
      </div>
    </div>
  </div>

  <script>
    const vscode = acquireVsCodeApi();
    const hdr = document.getElementById("hdr");
    const stateDot = document.getElementById("stateDot");
    const stateText = document.getElementById("stateText");
    const retryHdrBtn = document.getElementById("retryHdrBtn");
    const gate = document.getElementById("gate");
    const stage = document.getElementById("stage");
    const chassis = document.getElementById("chassis");
    const oled = document.getElementById("oled");
    const island = document.getElementById("island");
    const canvas = document.getElementById("screenCanvas");
    const overlay = document.getElementById("overlay");
    const ovSpin = document.getElementById("ovSpin");
    const ovText = document.getElementById("ovText");
    const ovRetryBtn = document.getElementById("ovRetryBtn");

    let nativeW = 1170;
    let nativeH = 2532;
    let hasFrame = false;
    let currentSnap = { phase: "disconnected" };
    let dragStart = null;

    // FPS counter
    let frameTimes = [];
    let currentFps = 0;

    // WebGL2 GPU Hardware Trilinear Mipmap Renderer (0.2ms GPU downsampling, razor-sharp Retina!)
    const gl = canvas.getContext("webgl2", { alpha: false, antialias: true, powerPreference: "high-performance" });
    let glProg = null;
    let glTex = null;
    let anisoExt = null;
    if (gl) {
      const vs = gl.createShader(gl.VERTEX_SHADER);
      gl.shaderSource(vs, "#version 300 es\\nconst vec2 p[4]=vec2[](vec2(-1,-1),vec2(1,-1),vec2(-1,1),vec2(1,1));const vec2 u[4]=vec2[](vec2(0,1),vec2(1,1),vec2(0,0),vec2(1,0));out vec2 vUv;void main(){vUv=u[gl_VertexID];gl_Position=vec4(p[gl_VertexID],0,1);}");
      gl.compileShader(vs);
      const fs = gl.createShader(gl.FRAGMENT_SHADER);
      gl.shaderSource(fs, "#version 300 es\\nprecision highp float;in vec2 vUv;uniform sampler2D tex;out vec4 col;void main(){col=texture(tex,vUv);}");
      gl.compileShader(fs);
      glProg = gl.createProgram();
      gl.attachShader(glProg, vs);
      gl.attachShader(glProg, fs);
      gl.linkProgram(glProg);
      gl.useProgram(glProg);
      glTex = gl.createTexture();
      gl.bindTexture(gl.TEXTURE_2D, glTex);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
      anisoExt = gl.getExtension("EXT_texture_filter_anisotropic");
      if (anisoExt) {
        const maxAniso = gl.getParameter(anisoExt.MAX_TEXTURE_MAX_ANISOTROPY_EXT);
        gl.texParameterf(gl.TEXTURE_2D, anisoExt.TEXTURE_MAX_ANISOTROPY_EXT, Math.min(8, maxAniso));
      }
    }

    document.getElementById("connectBtn").addEventListener("click", () => vscode.postMessage({ command: "connect" }));
    document.getElementById("runBtn").addEventListener("click", () => vscode.postMessage({ command: "runLive" }));
    retryHdrBtn.addEventListener("click", () => vscode.postMessage({ command: "retry" }));
    ovRetryBtn.addEventListener("click", () => vscode.postMessage({ command: "retry" }));

    function updateHeaderLabel() {
      const dev = currentSnap.device;
      if (!dev) return;
      const base = dev.name + " · ";
      if (currentSnap.phase === "connected") {
        stateText.textContent = base + "Connected" + (currentFps > 0 ? " · " + currentFps + " fps" : "");
      } else if (currentSnap.phase === "connecting") {
        stateText.textContent = base + "Connecting...";
      } else if (currentSnap.phase === "reconnecting") {
        stateText.textContent = base + "Reconnecting...";
      } else if (currentSnap.phase === "error") {
        stateText.textContent = base + "Error: " + (currentSnap.detail || "Failed");
      }
    }

    function applyState(snap) {
      currentSnap = snap;
      if (snap.phase === "disconnected" || !snap.device) {
        gate.style.display = "flex";
        hdr.style.display = "none";
        chassis.style.display = "none";
        hasFrame = false;
        return;
      }

      gate.style.display = "none";
      hdr.style.display = "flex";
      chassis.style.display = "flex";
      stateDot.className = "dot " + snap.phase;
      retryHdrBtn.style.display = snap.phase === "error" ? "inline-flex" : "none";
      updateHeaderLabel();
      layoutViewport();

      if (snap.phase === "error") {
        overlay.style.display = "flex";
        ovSpin.style.display = "none";
        ovText.textContent = snap.detail || "Connection error";
        ovRetryBtn.style.display = "inline-flex";
      } else if (snap.phase === "connecting" && !hasFrame) {
        overlay.style.display = "flex";
        ovSpin.style.display = "block";
        ovText.textContent = snap.detail || "Connecting to iPhone...";
        ovRetryBtn.style.display = "none";
      } else if (snap.phase === "reconnecting" && !hasFrame) {
        overlay.style.display = "flex";
        ovSpin.style.display = "block";
        ovText.textContent = "Reconnecting...";
        ovRetryBtn.style.display = "none";
      } else if (snap.phase === "connected" && hasFrame) {
        overlay.style.display = "none";
      }
    }

    function layoutViewport() {
      if (chassis.style.display === "none") return;
      const availW = Math.max(180, stage.clientWidth - 64);
      const availH = Math.max(320, stage.clientHeight - 56);
      const aspect = nativeW / nativeH;

      let cssH = availH;
      let cssW = Math.round(cssH * aspect);
      if (cssW > availW) {
        cssW = availW;
        cssH = Math.round(cssW / aspect);
      }

      const radius = Math.round(cssW * 0.115);
      oled.style.width = cssW + "px";
      oled.style.height = cssH + "px";
      oled.style.borderRadius = radius + "px";
      oled.parentElement.style.borderRadius = (radius + 9) + "px";
      oled.parentElement.parentElement.style.borderRadius = (radius + 12) + "px";
      island.style.height = Math.max(16, Math.round(cssH * 0.031)) + "px";
      island.style.top = Math.max(7, Math.round(cssH * 0.013)) + "px";

      const dpr = window.devicePixelRatio || 1;
      const targetW = Math.round(cssW * dpr);
      const targetH = Math.round(cssH * dpr);
      if (canvas.width !== targetW || canvas.height !== targetH) {
        canvas.width = targetW;
        canvas.height = targetH;
        canvas.style.width = cssW + "px";
        canvas.style.height = cssH + "px";
        if (gl && hasFrame) {
          gl.viewport(0, 0, targetW, targetH);
          gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
        }
      }
    }

    window.addEventListener("resize", layoutViewport);

    async function renderFrameDataUrl(dataUrl) {
      try {
        const res = await fetch(dataUrl);
        const blob = await res.blob();
        const bmp = await createImageBitmap(blob);

        const sizeChanged = bmp.width !== nativeW || bmp.height !== nativeH;
        nativeW = bmp.width || 1170;
        nativeH = bmp.height || 2532;
        hasFrame = true;
        canvas.style.display = "block";
        island.style.display = "block";
        if (currentSnap.phase === "connected") {
          overlay.style.display = "none";
        }
        if (sizeChanged) layoutViewport();

        if (gl) {
          gl.bindTexture(gl.TEXTURE_2D, glTex);
          gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, bmp);
          gl.generateMipmap(gl.TEXTURE_2D);
          gl.viewport(0, 0, canvas.width, canvas.height);
          gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
        }
        bmp.close();

        const now = performance.now();
        frameTimes.push(now);
        while (frameTimes.length > 0 && now - frameTimes[0] > 1000) frameTimes.shift();
        currentFps = frameTimes.length;
        updateHeaderLabel();
      } catch {}
      vscode.postMessage({ command: "frameAck" });
    }

    function norm(cx, cy) {
      const r = canvas.getBoundingClientRect();
      return {
        x: Math.min(1, Math.max(0, (cx - r.left) / r.width)),
        y: Math.min(1, Math.max(0, (cy - r.top) / r.height))
      };
    }

    canvas.addEventListener("mousedown", (e) => {
      dragStart = { cx: e.clientX, cy: e.clientY, ...norm(e.clientX, e.clientY) };
    });
    window.addEventListener("mouseup", (e) => {
      if (!dragStart) return;
      const end = norm(e.clientX, e.clientY);
      if (Math.hypot(e.clientX - dragStart.cx, e.clientY - dragStart.cy) < 8) {
        vscode.postMessage({ command: "tap", x: dragStart.x, y: dragStart.y });
      } else {
        vscode.postMessage({ command: "swipe", x1: dragStart.x, y1: dragStart.y, x2: end.x, y2: end.y });
      }
      dragStart = null;
    });

    window.addEventListener("message", (ev) => {
      const m = ev.data;
      if (m.type === "state") {
        applyState(m.snapshot);
      } else if (m.type === "frame") {
        renderFrameDataUrl(m.dataUrl);
      }
    });
  </script>
</body>
</html>`;
  }

  public dispose() {
    this.stopStream();
    try {
      if (fs.existsSync(this.tmpPngPath)) fs.unlinkSync(this.tmpPngPath);
    } catch {}
    LivePreviewPanel.currentPanel = undefined;
    this.panel.dispose();
    while (this.disposables.length) this.disposables.pop()?.dispose();
  }
}
