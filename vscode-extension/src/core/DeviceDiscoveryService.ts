import { IOSDevice } from "./models";
import { XtoolBinary } from "./XtoolBinary";

export class DeviceDiscoveryService {
  public constructor(private readonly binary: XtoolBinary) {}

  public async discoverDevices(): Promise<IOSDevice[]> {
    try {
      const { stdout } = await this.binary.exec(["devices"], 8000);
      const devices: IOSDevice[] = [];
      for (const line of stdout.split(/\r?\n/)) {
        const parsed = IOSDevice.fromCliLine(line);
        if (parsed) {
          devices.push(parsed);
        }
      }
      return devices;
    } catch {
      return [];
    }
  }
}
