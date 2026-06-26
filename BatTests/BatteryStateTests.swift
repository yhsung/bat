// BatTests/BatteryStateTests.swift
import XCTest
@testable import bat

final class BatteryStateTests: XCTestCase {
    func test_parsesPercentage_fromCurrentAndMax() {
        let dict: [String: Any] = [
            "CurrentCapacity": 75, "MaxCapacity": 100,
            "IsCharging": false, "Temperature": 0, "CycleCount": 0
        ]
        XCTAssertEqual(BatteryState(from: dict).percentage, 75)
    }

    func test_percentageUsesRatio_whenMaxIsNotHundred() {
        let dict: [String: Any] = [
            "CurrentCapacity": 60, "MaxCapacity": 80,
            "IsCharging": false, "Temperature": 0, "CycleCount": 0
        ]
        XCTAssertEqual(BatteryState(from: dict).percentage, 75)
    }

    func test_parsesIsCharging() {
        let dict: [String: Any] = [
            "CurrentCapacity": 50, "MaxCapacity": 100,
            "IsCharging": true, "Temperature": 0, "CycleCount": 0
        ]
        XCTAssertTrue(BatteryState(from: dict).isCharging)
    }

    func test_parsesTemperature_inHundredthsOfCelsius() {
        let dict: [String: Any] = [
            "CurrentCapacity": 50, "MaxCapacity": 100,
            "IsCharging": false, "Temperature": 2980, "CycleCount": 0
        ]
        XCTAssertEqual(BatteryState(from: dict).temperatureCelsius, 29.80, accuracy: 0.001)
    }

    func test_parsesCycleCount() {
        let dict: [String: Any] = [
            "CurrentCapacity": 50, "MaxCapacity": 100,
            "IsCharging": false, "Temperature": 0, "CycleCount": 42
        ]
        XCTAssertEqual(BatteryState(from: dict).cycleCount, 42)
    }

    func test_missingKeys_useSafeDefaults() {
        let state = BatteryState(from: [:])
        XCTAssertEqual(state.percentage, 0)
        XCTAssertFalse(state.isCharging)
        XCTAssertEqual(state.temperatureCelsius, 0.0)
        XCTAssertEqual(state.cycleCount, 0)
    }
}
