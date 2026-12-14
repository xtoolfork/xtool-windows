export type ConnectionPhase =
  | "disconnected"
  | "connecting"
  | "connected"
  | "reconnecting"
  | "error";

export interface SerializedDevice {
  readonly name: string;
  readonly transport: string;
  readonly udid: string;
}

export interface SerializedSnapshot {
  readonly phase: ConnectionPhase;
  readonly device: SerializedDevice | null;
  readonly detail?: string;
}

export class IOSDevice {
  public constructor(
    public readonly name: string,
    public readonly transport: string,
    public readonly udid: string,
    public readonly address?: string
  ) {}

  public static fromCliLine(rawLine: string): IOSDevice | null {
    const line = rawLine.trim();
    if (!line) {
      return null;
    }
    const match = line.match(/^(.+?)\s*\[([^\]]+)\]:\s*(\S+)$/);
    if (!match) {
      return null;
    }
    return new IOSDevice(match[1].trim(), match[2].trim(), match[3].trim());
  }

  public toJSON(): SerializedDevice {
    return {
      name: this.name,
      transport: this.transport,
      udid: this.udid
    };
  }
}

export class ConnectionSnapshot {
  private constructor(
    public readonly phase: ConnectionPhase,
    public readonly device: IOSDevice | null,
    public readonly detail?: string
  ) {}

  public static disconnected(): ConnectionSnapshot {
    return new ConnectionSnapshot("disconnected", null);
  }

  public static connecting(device: IOSDevice, detail = "Opening CoreDevice tunnel..."): ConnectionSnapshot {
    return new ConnectionSnapshot("connecting", device, detail);
  }

  public static connected(device: IOSDevice, transport?: string): ConnectionSnapshot {
    return new ConnectionSnapshot("connected", device, transport ? `Connected via ${transport}` : "Connected");
  }

  public static reconnecting(device: IOSDevice, detail?: string): ConnectionSnapshot {
    return new ConnectionSnapshot("reconnecting", device, detail);
  }

  public static error(device: IOSDevice, detail: string): ConnectionSnapshot {
    return new ConnectionSnapshot("error", device, detail);
  }

  public get hasDevice(): boolean {
    return this.device !== null;
  }

  public get statusLabel(): string {
    switch (this.phase) {
      case "connecting":
        return "Connecting...";
      case "connected":
        return this.detail || "Connected";
      case "reconnecting":
        return "Reconnecting...";
      case "error":
        return `Error: ${this.detail || "Failed"}`;
      default:
        return "Disconnected";
    }
  }

  public equals(other: ConnectionSnapshot): boolean {
    return (
      this.phase === other.phase &&
      this.device?.udid === other.device?.udid &&
      this.device?.address === other.device?.address &&
      this.detail === other.detail
    );
  }

  public toJSON(): SerializedSnapshot {
    return {
      phase: this.phase,
      device: this.device ? this.device.toJSON() : null,
      detail: this.detail
    };
  }
}

export class DeviceErrorFormatter {
  public static format(raw: string): string {
    const cleaned = raw.replace(/\s+/g, " ").trim();
    if (/locked|passcode|PasswordProtected/i.test(cleaned)) {
      return "iPhone is locked — unlock screen";
    }
    if (/trust|pair|Pairing/i.test(cleaned)) {
      return "Trust this computer on iPhone";
    }
    if (/Developer Mode|DeveloperDiskImage|DDI/i.test(cleaned)) {
      return "Enable Developer Mode on iPhone";
    }
    if (/not found|No device|Waiting for device|disconnected|EOF/i.test(cleaned)) {
      return "Device disconnected — check USB cable";
    }
    if (!cleaned) {
      return "Connection failed";
    }
    return cleaned.length > 72 ? `${cleaned.slice(0, 72)}...` : cleaned;
  }
}
