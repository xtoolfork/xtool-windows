import { frames } from "./PhoneFrames";
export class PreviewTemplate {
  public render(wsPort: number): string {
    return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src blob: data:; connect-src ws://127.0.0.1:${wsPort}; style-src 'unsafe-inline'; script-src 'unsafe-inline';" />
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
    padding: 0;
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
  .chassis-wrap {
    display: none;
    position: relative;
    align-items: center;
    justify-content: center;
  }
  .titanium-rim {
    position: relative;
    padding: 1px;
    border-radius: 50px;
    background: linear-gradient(145deg, #4a4a4f 0%, #262629 38%, #3c3c41 72%, #1d1d20 100%);
    box-shadow:
      0 4px 12px rgba(0, 0, 0, 0.22),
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
    padding: 3px;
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
    height: 1px;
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
  .hw-camera { right:-2px; top:69%; width:2px; height:8%; border-radius:2px; }
  .glass-bezel.home::after {
    content:""; position:absolute; width:14px; aspect-ratio:1; border-radius:50%;
    left:50%; bottom:10px; transform:translate(-50%,50%); border:2px solid #444;
  }
  .dynamic-island::after {
    content: "";
    position: absolute;
    right: 7%;
    top: 50%;
    transform: translateY(-50%);
    width: auto; aspect-ratio:1;
    height: 28%;
    border-radius: 50%;
    background: radial-gradient(circle at 35% 35%, #1d263b 0%, #090c14 70%);
  }
  canvas {
    display: none;
    cursor: pointer;
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
    touch-action: none;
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
      <button id="devicesBtn">Devices</button>
      <button id="runBtn" title="Build, install and rebuild on save">Run App</button>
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
        <div class="hw-btn hw-camera"></div>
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
    const frames = ${JSON.stringify(frames)};
    const WS_PORT = ${wsPort};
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

    let nativeW = 585;
    let nativeH = 1266;
    let hasFrame = false;
    let currentSnap = { phase: "disconnected", device: null };
    let frameTimes = [];
    let currentFps = 0;

    // WebGL2 GPU Hardware Mipmap Renderer
    const gl = canvas.getContext("webgl2", { alpha: false, antialias: true, desynchronized: true, powerPreference: "high-performance" });
    let glTex = null;
    let visibleSize = null;
    const probe = document.createElement("canvas").getContext("2d", { willReadFrequently: true });
    let trimX = 0, trimY = 0, nextProbe = 0;

    // HEVC frames can have alignment padding at the right and bottom.
    // Only trim a flat black strip with a clear boundary across several scan lines.
    function measurePadding(bmp, reset) {
      if (reset) {
        trimX = trimY = nextProbe = 0;
      }
      if (!probe || (trimX && trimY) || performance.now() < nextProbe) return;
      nextProbe = performance.now() + 1200;
      function edge(vertical) {
        const length = vertical ? bmp.height : bmp.width;
        const depth = Math.ceil(length * 0.04) + 3;
        const w = vertical ? 32 : depth;
        const h = vertical ? depth : 32;
        probe.canvas.width = w;
        probe.canvas.height = h;
        probe.imageSmoothingEnabled = false;
        probe.drawImage(bmp, vertical ? 0 : bmp.width - depth, vertical ? bmp.height - depth : 0,
          vertical ? bmp.width : depth, vertical ? depth : bmp.height, 0, 0, w, h);
        const data = probe.getImageData(0, 0, w, h).data;
        for (let d = 0; d < depth; d++) {
          let lit = 0, bright = 0;
          for (let i = 3; i < 29; i++) {
            const offset = 4 * (vertical ? (h - 1 - d) * w + i : i * w + w - 1 - d);
            const value = Math.max(data[offset], data[offset+1], data[offset+2]);
            if (value > 18) lit++;
            if (value > 70) bright++;
          }
          if (lit >= 3) return bright >= 14 && d >= 2 && d <= length * 0.04 ? d : 0;
        }
        return 0;
      }
      if (!trimX) trimX = edge(false);
      if (!trimY) trimY = edge(true);
    }
    if (gl) {
      const vs = gl.createShader(gl.VERTEX_SHADER);
      gl.shaderSource(vs, "#version 300 es\\nconst vec2 p[4]=vec2[](vec2(-1,-1),vec2(1,-1),vec2(-1,1),vec2(1,1));const vec2 u[4]=vec2[](vec2(0,1),vec2(1,1),vec2(0,0),vec2(1,0));out vec2 vUv;void main(){vUv=u[gl_VertexID];gl_Position=vec4(p[gl_VertexID],0,1);}");
      gl.compileShader(vs);
      const fs = gl.createShader(gl.FRAGMENT_SHADER);
      gl.shaderSource(fs, "#version 300 es\\nprecision highp float;in vec2 vUv;uniform sampler2D tex;uniform vec2 visibleSize;out vec4 col;void main(){col=texture(tex,vUv*visibleSize);}");
      gl.compileShader(fs);
      const prog = gl.createProgram();
      gl.attachShader(prog, vs);
      gl.attachShader(prog, fs);
      gl.linkProgram(prog);
      gl.useProgram(prog);
      visibleSize = gl.getUniformLocation(prog, "visibleSize");
      gl.uniform2f(visibleSize, 1, 1);
      glTex = gl.createTexture();
      gl.bindTexture(gl.TEXTURE_2D, glTex);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
      const aniso = gl.getExtension("EXT_texture_filter_anisotropic");
      if (aniso) {
        const maxA = gl.getParameter(aniso.MAX_TEXTURE_MAX_ANISOTROPY_EXT);
        gl.texParameterf(gl.TEXTURE_2D, aniso.TEXTURE_MAX_ANISOTROPY_EXT, Math.min(8, maxA));
      }
    }

    // Latest-slot lock-free frame decoder (always renders newest frame, zero queue lag!)
    let latestBlob = null;
    let decoding = false;

    async function pumpDecode() {
      if (decoding || !latestBlob) return;
      decoding = true;
      while (latestBlob) {
        const blob = latestBlob;
        latestBlob = null;
        try {
          const sessionId = currentSnap.sessionId;
          const bmp = await createImageBitmap(blob);
          if (!currentSnap.device || sessionId !== currentSnap.sessionId) {
            bmp.close();
            continue;
          }
          const sizeChanged = bmp.width !== nativeW || bmp.height !== nativeH;
          measurePadding(bmp, sizeChanged || !hasFrame);
          nativeW = bmp.width || 585;
          nativeH = bmp.height || 1266;
          if (!hasFrame) {
            hasFrame = true;
            canvas.style.display = "block";
            layoutViewport();
          }
          if (currentSnap.phase === "connected") {
            overlay.style.display = "none";
          }
          if (sizeChanged) layoutViewport();

          if (gl) {
            gl.uniform2f(visibleSize, 1 - trimX / nativeW, 1 - trimY / nativeH);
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
          if (frameTimes.length !== currentFps) {
            currentFps = frameTimes.length;
            updateHeaderLabel();
          }
        } catch {}
      }
      decoding = false;
    }

    // Direct Binary WebSocket to Extension Host (bypasses VS Code JSON IPC!)
    let ws = null;
    function connectWs() {
      ws = new WebSocket("ws://127.0.0.1:" + WS_PORT);
      ws.binaryType = "blob";
      ws.onmessage = (ev) => {
        latestBlob = ev.data;
        pumpDecode();
      };
      ws.onclose = () => {
        stopGesture();
        setTimeout(connectWs, 500);
      };
    }
    connectWs();

    function sendWsTouch(cmd) {
      if (ws && ws.readyState === WebSocket.OPEN) {
        ws.send(cmd);
      }
    }

    document.getElementById("devicesBtn").onclick = () => vscode.postMessage({ command: "connect" });
    document.getElementById("connectBtn").addEventListener("click", () => vscode.postMessage({ command: "connect" }));
    document.getElementById("runBtn").addEventListener("click", () => vscode.postMessage({ command: "runLive" }));
    retryHdrBtn.addEventListener("click", () => vscode.postMessage({ command: "retry" }));
    ovRetryBtn.addEventListener("click", () => vscode.postMessage({ command: "retry" }));

    function updateHeaderLabel() {
      const dev = currentSnap.device;
      if (!dev) return;
      const profile = frames[currentSnap.model];
      const base = (profile ? "iPhone " + profile[0] : dev.name) + " · ";
      if (currentSnap.phase === "connected") {
        stateText.textContent = base + (currentSnap.detail || "Connected") + (currentFps > 0 ? " · " + currentFps + " fps" : "");
      } else if (currentSnap.phase === "connecting") {
        stateText.textContent = base + "Connecting...";
      } else if (currentSnap.phase === "reconnecting") {
        stateText.textContent = base + "Reconnecting...";
      } else if (currentSnap.phase === "error") {
        stateText.textContent = base + "Error: " + (currentSnap.detail || "Failed");
      }
    }

    function applyState(snap) {
      if (currentSnap.sessionId !== snap.sessionId || !snap.device || snap.phase === "reconnecting") {
        latestBlob = null;
        hasFrame = false;
        canvas.style.display = "none";
        currentFps = 0;
        frameTimes.length = 0;
      }
      currentSnap = snap;
      const run = document.getElementById("runBtn");
      run.hidden = !snap.runRoute;
      run.textContent = "Run App via " + (snap.runRoute || "");
      document.getElementById("devicesBtn").className = snap.runRoute ? "secondary" : "";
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
      } else if ((snap.phase === "connecting" || snap.phase === "reconnecting") && !hasFrame) {
        overlay.style.display = "flex";
        ovSpin.style.display = "block";
        ovText.textContent = snap.detail || "Connecting...";
        ovRetryBtn.style.display = "none";
      } else if (snap.phase === "connected" && !hasFrame) {
        ovText.textContent = "Waiting for preview to render...";
      } else if (snap.phase === "connected" && hasFrame) {
        overlay.style.display = "none";
      }
    }

    function layoutViewport() {
      if (chassis.style.display === "none") return;
      const profile = frames[currentSnap.model];
      const landscape = nativeW > nativeH;
      const [name, , , px, lines, ppi, corner, kind] = profile ||
        ["", 0, 0, 0, 0, 0, 0, "plain"];
      const known = !!profile && !landscape;
      const ratio = known ? lines / px : nativeH / nativeW;
      // Reserve the same slim border on every edge, including the metal lip.
      const home = known && kind === "home";
      const edgeX = Math.min(5, Math.max(3, stage.clientHeight * 0.005));
      const edgeY = home ? 22 : edgeX;
      const metal = 1;
      const cssW = Math.max(1, Math.min(stage.clientWidth - 16 - 2 * edgeX,
        (stage.clientHeight - 16 - 2 * edgeY) / ratio));
      const cssH = cssW * ratio;
      const point = known ? cssW * (ppi === 326 ? 2 : 3) / px : cssW / 390;
      const radius = known ? corner * point : cssW * 0.035;
      const glass = oled.parentElement;
      const rim = glass.parentElement;
      const notch = kind === "notch" || kind === "wide";
      const outerRadius = home ? 18 : radius + edgeX;
      oled.style.width = cssW + "px";
      oled.style.height = cssH + "px";
      oled.style.borderRadius = radius + "px";
      glass.classList.toggle("home", home);
      glass.style.padding = (edgeY-metal) + "px " + (edgeX-metal) + "px";
      glass.style.borderRadius = (outerRadius-metal) + "px";
      rim.style.padding = metal + "px";
      rim.style.borderRadius = outerRadius + "px";
      rim.querySelectorAll(".hw-btn").forEach((btn, i) => {
        const camera = i === 4;
        btn.hidden = !known || (camera && !/^(16 |16$|17 |17$|18 |Air)/.test(name));
        btn.style.height = [0.037,0.067,0.067,0.105,0.08][i] * cssH + "px";
      });
      const speaker = glass.querySelector(".earpiece");
      speaker.style.top = (home ? edgeY * 0.5 : kind === "wide" ? point * 18 : (edgeY - metal - 1) / 2) + "px";
      speaker.style.width = 42 * point + "px";
      speaker.style.zIndex = 3;
      speaker.hidden = !known;
      island.style.display = known && !home && hasFrame ? "block" : "none";
      island.style.width = (kind === "wide" ? 209 : notch ? 160 : kind === "compact" ? 78 : 126) * point + "px";
      island.style.height = (notch ? 31 : 37) * point + "px";
      island.style.top = (notch ? 0 : 11 * point) + "px";
      island.style.borderRadius = notch ? "0 0 " + 18*point + "px " + 18*point + "px" : "999px";

      const dpr = window.devicePixelRatio || 1;
      const targetW = Math.round(cssW * dpr);
      const targetH = Math.round(cssH * dpr);
      if (canvas.width !== targetW || canvas.height !== targetH) {
        canvas.width = targetW;
        canvas.height = targetH;

        if (gl && hasFrame) {
          gl.viewport(0, 0, targetW, targetH);
          gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
        }
      }
    }

    window.addEventListener("resize", layoutViewport);

    // One active contact shared by pointer capture and wheel gestures.
    let pointer = null, contact = null, wheel = null, raf = 0, releaseTimer = 0;
    const clamp = (v, min = 0, max = 1) => Math.min(max, Math.max(min, v));
    function norm(e) {
      const r = canvas.getBoundingClientRect();
      return { x: clamp((e.clientX-r.left)/r.width), y: clamp((e.clientY-r.top)/r.height) };
    }
    function touch(type, p) {
      sendWsTouch(type + " " + p.x.toFixed(5) + " " + p.y.toFixed(5));
      contact = type === "up" ? null : p;
    }
    function stopGesture() {
      cancelAnimationFrame(raf);
      clearTimeout(releaseTimer);
      if (contact) touch("up", contact);
      pointer = wheel = null;
      raf = 0;
    }
    const ready = () => hasFrame && currentSnap.phase === "connected";
    canvas.addEventListener("pointerdown", e => {
      if (!ready() || !e.isPrimary || e.button !== 0 || pointer) return;
      e.preventDefault();
      stopGesture();
      canvas.setPointerCapture(e.pointerId);
      pointer = { id:e.pointerId, x:e.clientX, y:e.clientY, start:performance.now(), moved:false };
      touch("down", norm(e));
    });
    function track(e) {
      if (!pointer || pointer.id !== e.pointerId) return;
      if (Math.hypot(e.clientX-pointer.x, e.clientY-pointer.y) > 2) pointer.moved = true;
      if (!pointer.moved) return;
      const p = norm(e);
      if (p.x !== contact.x || p.y !== contact.y) touch("move", p);
    }
    canvas.addEventListener("pointermove", track);
    canvas.addEventListener("pointerup", e => {
      if (!pointer || pointer.id !== e.pointerId) return;
      track(e);
      const delay = pointer.moved ? 0 : 85 - (performance.now()-pointer.start);
      pointer = null;
      if (delay > 0) releaseTimer = setTimeout(stopGesture, delay);
      else stopGesture();
    });
    for (const event of ["pointercancel", "lostpointercapture"]) {
      canvas.addEventListener(event, e => {
        if (pointer && pointer.id === e.pointerId) stopGesture();
      });
    }
    window.addEventListener("blur", stopGesture);
    document.addEventListener("visibilitychange", () => { if (document.hidden) stopGesture(); });

    function scrollFrame(now) {
      raf = 0;
      if (!wheel || !ready()) return stopGesture();
      const w = wheel;
      const fraction = 1 - Math.exp(-clamp(now-w.tick, 4, 32)/28);
      w.tick = now;
      if (!contact) {
        if (Math.hypot(w.dx, w.dy) < 0.008) {
          if (now-w.last > 90) return stopGesture();
          raf = requestAnimationFrame(scrollFrame);
          return;
        }
        touch("down", { x:clamp(w.x, 0.22, 0.78), y:clamp(w.y, 0.26, 0.74) });
      }
      const dx = w.dx*fraction, dy = w.dy*fraction;
      const x = contact.x-dx, y = contact.y-dy;
      const p = { x:clamp(x,0.06,0.94), y:clamp(y,0.08,0.92) };
      w.dx -= contact.x-p.x;
      w.dy -= contact.y-p.y;
      touch("move", p);
      if (x !== p.x || y !== p.y) {
        touch("up", p);
        w.x = w.dx > 0 ? 0.75 : w.dx < 0 ? 0.25 : p.x;
        w.y = w.dy > 0 ? 0.74 : w.dy < 0 ? 0.26 : p.y;
      }
      if (now-w.last > 60 && Math.hypot(w.dx,w.dy) < 0.002) return stopGesture();
      raf = requestAnimationFrame(scrollFrame);
    }
    canvas.addEventListener("wheel", e => {
      if (!ready() || pointer || e.ctrlKey) return;
      e.preventDefault();
      const r = canvas.getBoundingClientRect();
      const unit = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? r.height : 1;
      const now = performance.now();
      if (!wheel) {
        stopGesture();
        wheel = { ...norm(e), tick:now-16, dx:0, dy:0 };
      }
      wheel.last = now;
      wheel.dx = clamp(wheel.dx + (e.deltaX || (e.shiftKey ? e.deltaY : 0))*unit/r.width,-1,1);
      wheel.dy = clamp(wheel.dy + (e.shiftKey ? 0 : e.deltaY)*unit/r.height,-1,1);
      if (!raf) raf = requestAnimationFrame(scrollFrame);
    }, { passive:false });

    window.addEventListener("message", (ev) => {
      const m = ev.data;
      if (m.type === "state") {
        if (m.snapshot.phase !== "connected" || currentSnap.sessionId !== m.snapshot.sessionId) stopGesture();
        applyState(m.snapshot);
      }
    });
  </script>
</body>
</html>`;
  }
}
