// bat/UI/BatteryMenuBarLabel.swift
import SwiftUI

struct BatteryMenuBarLabel: View {
    let state: BatteryState

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: iconName)
            Text("\(state.percentage)%")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
        }
    }

    private var iconName: String {
        if state.isCharging { return "battery.100.bolt" }
        switch state.percentage {
        case 75...: return "battery.100"
        case 50...: return "battery.75"
        case 25...: return "battery.50"
        case 10...: return "battery.25"
        default:    return "battery.0"
        }
    }
}
