import Foundation
import Testing
@testable import XKit

struct EntitlementsTests {
    private func parse(_ plist: [String: Any]) throws -> (Entitlements, [any Entitlement]) {
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        let entitlements = try PropertyListDecoder().decode(Entitlements.self, from: data)
        return (entitlements, try entitlements.entitlements())
    }

    /// What a VPN app's packet tunnel extension declares: the entitlement's value is a list of
    /// provider types, not a Bool.
    @Test
    func parsesNetworkExtensionProviderList() throws {
        let (_, parsed) = try parse([
            "com.apple.developer.networking.networkextension": ["packet-tunnel-provider"],
            "com.apple.security.application-groups": ["group.org.example.vpn"],
            "com.apple.developer.networking.vpn.api": ["allow-vpn"],
        ])
        let networkExtension = try #require(parsed.compactMap { $0 as? NetworkExtensionEntitlement }.first)
        #expect(networkExtension.rawValue == ["packet-tunnel-provider"])
        let personalVPN = try #require(parsed.compactMap { $0 as? PersonalVPNEntitlement }.first)
        #expect(personalVPN.rawValue == ["allow-vpn"])
    }

    /// A paid team's App ID gets the capability of every entitlement the app declares; otherwise
    /// the profile lacks it and the device refuses the install.
    @Test
    func requestsCapabilitiesForDeclaredEntitlements() throws {
        let (_, parsed) = try parse([
            "com.apple.developer.networking.networkextension": ["packet-tunnel-provider"],
            "com.apple.developer.networking.vpn.api": ["allow-vpn"],
            "com.apple.developer.associated-domains": ["applinks:example.org"],
            "com.apple.developer.game-center": true,
            "com.apple.developer.icloud-services": ["CloudKit"],
            "com.apple.developer.icloud-container-identifiers": ["iCloud.org.example.app"],
            "com.apple.developer.default-data-protection": "NSFileProtectionComplete",
            "com.apple.developer.networking.wifi-info": true,
        ])
        let capabilities = Set(parsed.compactMap(\.anyCapability).compactMap(\.capabilityType.value1))
        #expect(capabilities == [
            .networkExtensions, .personalVpn, .associatedDomains, .gameCenter, .icloud,
            .dataProtection, .accessWifiInformation,
        ])
    }

    /// Entitlements kept opaquely (only their capability matters) round-trip unchanged.
    @Test
    func keepsOpaqueEntitlementValues() throws {
        var (entitlements, _) = try parse([
            "com.apple.developer.icloud-container-identifiers": ["iCloud.org.example.app"],
            "com.apple.developer.game-center": true,
        ])
        try entitlements.updateEntitlements { _ in }
        let data = try PropertyListEncoder().encode(entitlements)
        let plist = try #require(
            try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        )
        #expect(plist["com.apple.developer.icloud-container-identifiers"] as? [String] == ["iCloud.org.example.app"])
        #expect(plist["com.apple.developer.game-center"] as? Bool == true)
    }
}
