import * as vscode from "vscode";
import * as http from "http";
import * as crypto from "crypto";
import { Duplex } from "stream";

export type TouchInputHandler = (line: string) => void;

/**
 * Minimalist zero-dependency RFC-6455 binary WebSocket server bound strictly to 127.0.0.1.
 * Pushes raw JPEG frames directly to the Webview socket without base64 or VS Code JSON IPC hops,
 * and receives real-time 60Hz touch commands (`down x y`, `move x y`, `up x y`) back.
 */
export class LocalFrameRelayServer implements vscode.Disposable {
  private server: http.Server | undefined;
  private readonly clients = new Set<Duplex>();
  private boundPort = 0;
  private touchHandler: TouchInputHandler | undefined;

  public get port(): number {
    return this.boundPort;
  }

  public onTouchCommand(handler: TouchInputHandler): void {
    this.touchHandler = handler;
  }

  public start(): Promise<number> {
    if (this.server && this.boundPort > 0) {
      return Promise.resolve(this.boundPort);
    }

    return new Promise((resolve, reject) => {
      const srv = http.createServer((_req, res) => {
        res.writeHead(426);
        res.end();
      });

      srv.on("upgrade", (req, socket) => {
        const key = req.headers["sec-websocket-key"];
        if (typeof key !== "string") {
          socket.destroy();
          return;
        }
        const accept = crypto
          .createHash("sha1")
          .update(key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")
          .digest("base64");

        socket.write(
          [
            "HTTP/1.1 101 Switching Protocols",
            "Upgrade: websocket",
            "Connection: Upgrade",
            `Sec-WebSocket-Accept: ${accept}`,
            "\r\n"
          ].join("\r\n")
        );

        if ("setNoDelay" in socket && typeof (socket as any).setNoDelay === "function") {
          (socket as any).setNoDelay(true);
        }

        this.clients.add(socket);
        this.attachClientReader(socket);

        const cleanup = () => {
          this.clients.delete(socket);
        };
        socket.on("close", cleanup);
        socket.on("end", cleanup);
        socket.on("error", cleanup);
      });

      srv.on("error", reject);
      srv.listen(0, "127.0.0.1", () => {
        const addr = srv.address();
        this.boundPort = typeof addr === "object" && addr ? addr.port : 0;
        this.server = srv;
        resolve(this.boundPort);
      });
    });
  }

  public broadcastBinaryFrame(jpeg: Buffer): void {
    if (this.clients.size === 0) {
      return;
    }
    const frame = this.encodeBinaryWsFrame(jpeg);
    for (const sock of this.clients) {
      // Backpressure guard: drop frame for this socket if kernel send buffer is congested (>256 KB)
      const writableLen = (sock as any).writableLength ?? 0;
      if (writableLen < 262144) {
        sock.write(frame);
      }
    }
  }

  private encodeBinaryWsFrame(payload: Buffer): Buffer {
    const len = payload.length;
    let header: Buffer;
    if (len < 126) {
      header = Buffer.allocUnsafe(2);
      header[0] = 0x82; // FIN + binary opcode
      header[1] = len;
    } else if (len < 65536) {
      header = Buffer.allocUnsafe(4);
      header[0] = 0x82;
      header[1] = 126;
      header.writeUInt16BE(len, 2);
    } else {
      header = Buffer.allocUnsafe(10);
      header[0] = 0x82;
      header[1] = 127;
      header.writeUInt32BE(0, 2);
      header.writeUInt32BE(len, 6);
    }
    return Buffer.concat([header, payload]);
  }

  private attachClientReader(socket: Duplex): void {
    let buf: Buffer = Buffer.alloc(0);
    socket.on("data", (chunk: Buffer) => {
      buf = buf.length === 0 ? chunk : Buffer.concat([buf, chunk]);
      while (buf.length >= 2) {
        const opcode = buf[0] & 0x0f;
        const masked = (buf[1] & 0x80) !== 0;
        let payloadLen = buf[1] & 0x7f;
        let offset = 2;

        if (payloadLen === 126) {
          if (buf.length < 4) return;
          payloadLen = buf.readUInt16BE(2);
          offset = 4;
        } else if (payloadLen === 127) {
          if (buf.length < 10) return;
          payloadLen = buf.readUInt32BE(6);
          offset = 10;
        }

        const maskLen = masked ? 4 : 0;
        const totalLen = offset + maskLen + payloadLen;
        if (buf.length < totalLen) {
          return;
        }

        if (opcode === 0x08) {
          socket.end();
          return;
        }

        if (opcode === 0x01 && this.touchHandler) {
          const payload = Buffer.from(buf.subarray(offset + maskLen, totalLen));
          if (masked) {
            const mask = buf.subarray(offset, offset + 4);
            for (let i = 0; i < payload.length; i++) {
              payload[i] ^= mask[i & 3];
            }
          }
          const text = payload.toString("utf8").trim();
          if (text) {
            this.touchHandler(text);
          }
        }

        buf = buf.subarray(totalLen);
      }
    });
  }

  public dispose(): void {
    for (const sock of this.clients) {
      try {
        sock.destroy();
      } catch {}
    }
    this.clients.clear();
    if (this.server) {
      this.server.close();
      this.server = undefined;
    }
    this.boundPort = 0;
  }
}
