//
//  SigningContext.swift
//  XKit
//
//  Created by Kabir Oberai on 13/10/19.
//  Copyright © 2019 Kabir Oberai. All rights reserved.
//

import Foundation
import DeveloperAPI

public struct SigningContext: Sendable {

    public struct TargetDevice: Sendable, Hashable {
        public var udid: String
        public var name: String
    }

    public var auth: DeveloperAPIAuthData
    public var targetDevice: TargetDevice?
    /// Sign for the App Store (TestFlight) with a distribution certificate and App Store profiles,
    /// instead of for development on registered devices. Needs a paid team.
    public var distribution = false

    public var developerAPIClient: DeveloperAPIClient {
        DeveloperAPIClient(auth: auth)
    }

    public init(
        auth: DeveloperAPIAuthData,
        targetDevice: TargetDevice? = nil,
        distribution: Bool = false
    ) {
        self.auth = auth
        self.targetDevice = targetDevice
        self.distribution = distribution
    }

    /// Where the signing identity of this kind is kept: development and distribution separately.
    var signingInfoKey: String {
        distribution ? "\(auth.identityID).distribution" : auth.identityID
    }

}

#if canImport(UIKit)
import UIKit
#endif
extension SigningContext {
    @MainActor public static var hostName: String {
        #if targetEnvironment(simulator)
        return "Simulator"
        #elseif canImport(UIKit)
        return UIDevice.current.name
        #elseif os(macOS)
        return Host.current().localizedName ?? "Mac"
        #else
        return "XTool Client"
        #endif
    }
}
