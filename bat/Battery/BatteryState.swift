// bat/Battery/BatteryState.swift
import IOKit

struct BatteryState {
    let percentage: Int
    let isCharging: Bool
    let temperatureCelsius: Double
    let cycleCount: Int

    init(from dict: [String: Any]) {
        let current = dict["CurrentCapacity"] as? Int ?? 0
        let max     = dict["MaxCapacity"]     as? Int ?? 100
        percentage         = max > 0 ? Int(Double(current) / Double(max) * 100) : 0
        isCharging         = dict["IsCharging"]  as? Bool   ?? false
        let tempRaw        = dict["Temperature"] as? Int    ?? 0
        temperatureCelsius = Double(tempRaw) / 100.0
        cycleCount         = dict["CycleCount"]  as? Int    ?? 0
    }

    static func current() -> BatteryState? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,
                          IOServiceMatching("IOPMPowerSource"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == kIOReturnSuccess,
              let dict = props?.takeRetainedValue() as? [String: Any]
        else { return nil }

        return BatteryState(from: dict)
    }
}
