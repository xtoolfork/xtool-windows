import Foundation
import ProtoCodable
import Superutils

// Entitlements that only need their capability turned on for the App ID: the profile then grants
// them (Associated Domains as `*`, Game Center, ...). Without that, a paid team's app keeps the
// entitlement in its signature while the profile lacks it, and the device refuses to install it
// ("entitlement ... not permitted by the provisioning profile"). The value is kept as is.
//
// Not covered: capabilities that also need identifiers assigned to the App ID (iCloud containers,
// Apple Pay merchant IDs, Wallet pass types). The capability is turned on, but the profile only
// lists identifiers assigned in the developer portal.

/// An entitlement value kept as it was declared.
public struct OpaqueEntitlementValue: Codable, @unchecked Sendable {
    public var element: CodableElement

    public init(from decoder: Decoder) throws {
        element = try CodableElement(from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try element.encode(to: encoder)
    }
}

/// An entitlement that needs `capability` on the App ID and nothing else.
protocol CapabilityOnlyEntitlement: Entitlement, EntitlementWithCapability {
    static var capability: DeveloperServicesCapability { get }
    var value: OpaqueEntitlementValue { get }
    init(value: OpaqueEntitlementValue)
}

extension CapabilityOnlyEntitlement {
    var capability: DeveloperServicesCapability { Self.capability }

    public init(from decoder: Decoder) throws {
        self.init(value: try OpaqueEntitlementValue(from: decoder))
    }

    public func encode(to encoder: Encoder) throws {
        try value.encode(to: encoder)
    }
}

extension EntitlementContainer {
    static let capabilityOnlyTypes: [ProtoCodable.Type] = [
        AssociatedDomainsEntitlement.self,
        GameCenterEntitlement.self,
        ICloudServicesEntitlement.self,
        ICloudContainersEntitlement.self,
        UbiquityKVStoreEntitlement.self,
        ApplePayEntitlement.self,
        WalletEntitlement.self,
        ClassKitEntitlement.self,
        AutoFillCredentialProviderEntitlement.self,
        AccessWiFiInformationEntitlement.self,
        HotspotConfigurationEntitlement.self,
        HLSLowLatencyEntitlement.self,
        NetworkCustomProtocolEntitlement.self,
        UserManagementEntitlement.self,
    ]
}

public struct GameCenterEntitlement: CapabilityOnlyEntitlement {
    public static let identifier = "com.apple.developer.game-center"
    static let capability = DeveloperServicesCapability(.gameCenter, isFree: false)
    public var value: OpaqueEntitlementValue
    public init(value: OpaqueEntitlementValue) { self.value = value }
}

/// iCloud: `CloudKit`, `CloudDocuments`, ...
public struct ICloudServicesEntitlement: CapabilityOnlyEntitlement {
    public static let identifier = "com.apple.developer.icloud-services"
    static let capability = DeveloperServicesCapability.iCloud
    public var value: OpaqueEntitlementValue
    public init(value: OpaqueEntitlementValue) { self.value = value }
}

public struct ICloudContainersEntitlement: CapabilityOnlyEntitlement {
    public static let identifier = "com.apple.developer.icloud-container-identifiers"
    static let capability = DeveloperServicesCapability.iCloud
    public var value: OpaqueEntitlementValue
    public init(value: OpaqueEntitlementValue) { self.value = value }
}

public struct UbiquityKVStoreEntitlement: CapabilityOnlyEntitlement {
    public static let identifier = "com.apple.developer.ubiquity-kvstore-identifier"
    static let capability = DeveloperServicesCapability.iCloud
    public var value: OpaqueEntitlementValue
    public init(value: OpaqueEntitlementValue) { self.value = value }
}

public struct ApplePayEntitlement: CapabilityOnlyEntitlement {
    public static let identifier = "com.apple.developer.in-app-payments"
    static let capability = DeveloperServicesCapability(.applePay, isFree: false)
    public var value: OpaqueEntitlementValue
    public init(value: OpaqueEntitlementValue) { self.value = value }
}

public struct WalletEntitlement: CapabilityOnlyEntitlement {
    public static let identifier = "com.apple.developer.pass-type-identifiers"
    static let capability = DeveloperServicesCapability(.wallet, isFree: false)
    public var value: OpaqueEntitlementValue
    public init(value: OpaqueEntitlementValue) { self.value = value }
}

public struct ClassKitEntitlement: CapabilityOnlyEntitlement {
    public static let identifier = "com.apple.developer.ClassKit-environment"
    static let capability = DeveloperServicesCapability(.classkit, isFree: false)
    public var value: OpaqueEntitlementValue
    public init(value: OpaqueEntitlementValue) { self.value = value }
}

public struct AutoFillCredentialProviderEntitlement: CapabilityOnlyEntitlement {
    public static let identifier = "com.apple.developer.authentication-services.autofill-credential-provider"
    static let capability = DeveloperServicesCapability(.autofillCredentialProvider, isFree: false)
    public var value: OpaqueEntitlementValue
    public init(value: OpaqueEntitlementValue) { self.value = value }
}

public struct AccessWiFiInformationEntitlement: CapabilityOnlyEntitlement {
    public static let identifier = "com.apple.developer.networking.wifi-info"
    static let capability = DeveloperServicesCapability(.accessWifiInformation, isFree: false)
    public var value: OpaqueEntitlementValue
    public init(value: OpaqueEntitlementValue) { self.value = value }
}

public struct HotspotConfigurationEntitlement: CapabilityOnlyEntitlement {
    public static let identifier = "com.apple.developer.networking.HotspotConfiguration"
    static let capability = DeveloperServicesCapability(.hotSpot, isFree: false)
    public var value: OpaqueEntitlementValue
    public init(value: OpaqueEntitlementValue) { self.value = value }
}

public struct HLSLowLatencyEntitlement: CapabilityOnlyEntitlement {
    public static let identifier = "com.apple.developer.coremedia.hls.low-latency"
    static let capability = DeveloperServicesCapability(.coremediaHlsLowLatency, isFree: false)
    public var value: OpaqueEntitlementValue
    public init(value: OpaqueEntitlementValue) { self.value = value }
}

public struct NetworkCustomProtocolEntitlement: CapabilityOnlyEntitlement {
    public static let identifier = "com.apple.developer.networking.custom-protocol"
    static let capability = DeveloperServicesCapability(.networkCustomProtocol, isFree: false)
    public var value: OpaqueEntitlementValue
    public init(value: OpaqueEntitlementValue) { self.value = value }
}

public struct UserManagementEntitlement: CapabilityOnlyEntitlement {
    public static let identifier = "com.apple.developer.user-management"
    static let capability = DeveloperServicesCapability(.userManagement, isFree: false)
    public var value: OpaqueEntitlementValue
    public init(value: OpaqueEntitlementValue) { self.value = value }
}

extension DeveloperServicesCapability {
    /// iCloud with the CloudKit-era configuration (what Xcode 6+ enables).
    static let iCloud = DeveloperServicesCapability(
        .icloud,
        isFree: false,
        settings: [.init(key: .init(.icloudVersion), options: [.init(key: .init(.xcode6))])]
    )
}
