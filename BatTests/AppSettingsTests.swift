// AppSettingsTests.swift
import XCTest
@testable import bat

final class AppSettingsTests: XCTestCase {
    func test_defaultChargeLimit_is80() {
        // Clear any stored value from previous runs
        UserDefaults.standard.removeObject(forKey: "chargeLimit")
        let settings = AppSettings()
        XCTAssertEqual(settings.chargeLimit, 80.0)
    }

    func test_defaultDischargeMode_isFalse() {
        UserDefaults.standard.removeObject(forKey: "dischargeMode")
        let settings = AppSettings()
        XCTAssertFalse(settings.dischargeMode)
    }

    func test_defaultLaunchAtLogin_isFalse() {
        UserDefaults.standard.removeObject(forKey: "launchAtLogin")
        let settings = AppSettings()
        XCTAssertFalse(settings.launchAtLogin)
    }
}
