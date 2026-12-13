import Foundation
import DeveloperAPI

public struct DeveloperServicesAddDeviceOperation: DeveloperServicesOperation {
    public let context: SigningContext
    public init(context: SigningContext) {
        self.context = context
    }

    public func perform() async throws {
        guard let targetDevice = context.targetDevice else { return }

        // try to register the device
        let response = try await context.developerAPIClient.devicesCreateInstance(
            body: .json(.init(data: .init(
                _type: .devices,
                attributes: .init(
                    name: targetDevice.name,
                    platform: .init(.ios),
                    udid: targetDevice.udid
                )
            )))
        )

        // A conflict can also mean registration failed. Only accept it if
        // the same device is already enabled in the current team.
        if case .conflict = response {
            let devices = try await context.developerAPIClient.devicesGetCollection(
                query: .init(filter_lbrack_udid_rbrack_: [targetDevice.udid])
            ).ok.body.json
            if devices.data.contains(where: {
                $0.attributes?.udid?.caseInsensitiveCompare(targetDevice.udid) == .orderedSame
                    && $0.attributes?.status?.value1 == .enabled
            }) {
                return
            }
        }

        // otherwise, we should get a 201 CREATED to indicate that the device
        // was added. any other case is unexpected, and this will throw.
        _ = try response.created
    }

}
