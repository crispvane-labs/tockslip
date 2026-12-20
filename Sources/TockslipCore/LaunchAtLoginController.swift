// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation
import ServiceManagement

/// Platform-neutral representation of `SMAppService.Status` for clean unit testing.
public enum LaunchAtLoginStatus: Equatable, Sendable {
    case enabled
    case notRegistered
    case requiresApproval
    case notFound
}

/// Outcome of toggling Launch At Login from the `Settings` menu.
public enum LaunchAtLoginToggleResult: Equatable, Sendable {
    case enabled
    case disabled
    case requiresApproval
    case failed(String)
}

/// Abstraction over `SMAppService.mainApp` so unit tests never mutate host macOS Login Items.
public protocol LaunchAtLoginServiceProtocol {
    var status: LaunchAtLoginStatus { get }
    func register() throws
    func unregister() throws
}

/// Live macOS App Sandbox & Mac App Store–compliant Launch At Login service (`SMAppService.mainApp`).
/// Requires zero extra entitlements and zero helper bundle.
public final class SMAppServiceLaunchAtLoginService: LaunchAtLoginServiceProtocol {
    public init() {}

    public var status: LaunchAtLoginStatus {
        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered:
            return .notRegistered
        case .notFound:
            return .notFound
        @unknown default:
            return .notRegistered
        }
    }

    public func register() throws {
        try SMAppService.mainApp.register()
    }

    public func unregister() throws {
        try SMAppService.mainApp.unregister()
    }
}

/// Coordinates Launch At Login state reads and toggles for the macOS `Settings` menu.
public final class LaunchAtLoginController {
    private let service: LaunchAtLoginServiceProtocol

    public init(service: LaunchAtLoginServiceProtocol = SMAppServiceLaunchAtLoginService()) {
        self.service = service
    }

    public var currentStatus: LaunchAtLoginStatus {
        service.status
    }

    public var isEnabled: Bool {
        service.status == .enabled
    }

    @discardableResult
    public func setEnabled(_ enabled: Bool) -> LaunchAtLoginToggleResult {
        do {
            if enabled {
                try service.register()
                switch service.status {
                case .enabled:
                    return .enabled
                case .requiresApproval:
                    return .requiresApproval
                default:
                    return .failed("Launch At Login could not be confirmed. Verify Tockslip in System Settings → General → Login Items.")
                }
            } else {
                try service.unregister()
                return .disabled
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    @discardableResult
    public func toggle() -> LaunchAtLoginToggleResult {
        setEnabled(!isEnabled)
    }
}
