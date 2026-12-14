import { IOSDevice } from "./models";
import { XtoolBinary } from "./XtoolBinary";

interface DeviceGroup {
  name: string;
  transports: Set<string>;
}

export class DeviceDiscoveryService {
  private static readonly TRANSPORT_ORDER = ["usb", "wi-fi"];

  public constructor(private readonly binary: XtoolBinary) {}

  /**
   * `xtool devices` prints one line per connection, so a phone on USB with Wi-Fi sync
   * shows up twice. Group by UDID: one entry per physical device, transports merged.
   */
  public async discoverDevices(): Promise<IOSDevice[]> {
    try {
      const { stdout } = await this.binary.exec(["devices", "--no-wait"], 8000);
      return DeviceDiscoveryService.groupByUdid(stdout);
    } catch {
      return [];
    }
  }

  public static groupByUdid(cliOutput: string): IOSDevice[] {
    const groups = new Map<string, DeviceGroup>();
    for (const line of cliOutput.split(/\r?\n/)) {
      const parsed = IOSDevice.fromCliLine(line);
      if (!parsed) {
        continue;
      }
      const group = groups.get(parsed.udid) ?? { name: parsed.name, transports: new Set<string>() };
      group.transports.add(DeviceDiscoveryService.normalizeTransport(parsed.transport));
      groups.set(parsed.udid, group);
    }

    return [...groups.entries()].map(
      ([udid, group]) => new IOSDevice(group.name, DeviceDiscoveryService.describe(group.transports), udid)
    );
  }

  private static normalizeTransport(raw: string): string {
    return /network|wifi|wi-fi/i.test(raw) ? "wi-fi" : raw.toLowerCase();
  }

  private static describe(transports: Set<string>): string {
    const known = DeviceDiscoveryService.TRANSPORT_ORDER.filter((t) => transports.has(t));
    const other = [...transports].filter((t) => !DeviceDiscoveryService.TRANSPORT_ORDER.includes(t));
    return [...known, ...other].join(" + ");
  }
}
