// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation
import XCTest
@testable import TockslipCore

final class LaunchAtLoginTests: XCTestCase {

    private final class MockLaunchAtLoginService: LaunchAtLoginServiceProtocol {
        var status: LaunchAtLoginStatus = .notRegistered
        var registerStatusAfterCall: LaunchAtLoginStatus = .enabled
        var shouldThrowOnRegister = false
        var shouldThrowOnUnregister = false
        private(set) var registerCalls = 0
        private(set) var unregisterCalls = 0

        struct MockError: LocalizedError {
            var errorDescription: String? { "Simulated login item error" }
        }

        func register() throws {
            registerCalls += 1
            if shouldThrowOnRegister { throw MockError() }
            status = registerStatusAfterCall
        }

        func unregister() throws {
            unregisterCalls += 1
            if shouldThrowOnUnregister { throw MockError() }
            status = .notRegistered
        }
    }

    func testToggleEnablesAndDisablesCleanly() {
        let mock = MockLaunchAtLoginService()
        let controller = LaunchAtLoginController(service: mock)

        XCTAssertFalse(controller.isEnabled)
        XCTAssertEqual(controller.toggle(), .enabled)
        XCTAssertTrue(controller.isEnabled)
        XCTAssertEqual(mock.registerCalls, 1)

        XCTAssertEqual(controller.toggle(), .disabled)
        XCTAssertFalse(controller.isEnabled)
        XCTAssertEqual(mock.unregisterCalls, 1)
    }

    func testRequiresApprovalAndFailureAreReportedSafely() {
        let mock = MockLaunchAtLoginService()
        mock.registerStatusAfterCall = .requiresApproval
        let controller = LaunchAtLoginController(service: mock)

        XCTAssertEqual(controller.setEnabled(true), .requiresApproval)
        XCTAssertFalse(controller.isEnabled)

        mock.shouldThrowOnRegister = true
        if case .failed(let message) = controller.setEnabled(true) {
            XCTAssertTrue(message.contains("Simulated login item error"))
        } else {
            XCTFail("Expected .failed result when register() throws")
        }
    }
}
