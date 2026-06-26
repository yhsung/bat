// bat/UI/MenuView.swift
import SwiftUI

struct MenuView: View {
    @EnvironmentObject var monitor:  BatteryMonitor
    @EnvironmentObject var client:   HelperClient
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {

            // Battery status
            GroupBox {
                VStack(alignment: .leading, spacing: 4) {
                    Label("\(monitor.state.percentage)%  \(monitor.state.isCharging ? "Charging" : "Not charging")",
                          systemImage: "battery.100")
                    Text(String(format: "%.1f °C  ·  %d cycles",
                                monitor.state.temperatureCelsius,
                                monitor.state.cycleCount))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Charge limit
            GroupBox("Charge Limit") {
                VStack(spacing: 4) {
                    HStack {
                        Text("Limit")
                        Spacer()
                        Text("\(Int(settings.chargeLimit))%")
                            .monospacedDigit()
                    }
                    Slider(value: $settings.chargeLimit, in: 20...100, step: 5) { editing in
                        if !editing {
                            client.setChargeLimit(UInt8(settings.chargeLimit))
                        }
                    }
                }
            }

            // Options
            GroupBox("Options") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Discharge Mode", isOn: $settings.dischargeMode)
                        .onChange(of: settings.dischargeMode) { enabled in
                            client.setDischargeMode(enabled)
                        }
                    Toggle("Launch at Login", isOn: $settings.launchAtLogin)
                        .onChange(of: settings.launchAtLogin) { enabled in
                            settings.applyLaunchAtLogin(enabled)
                        }
                }
            }

            // Error + reinstall
            if let error = client.lastError {
                GroupBox {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                        Button("Reinstall Helper…") { client.installHelper() }
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Divider()

            Button("Quit bat") { NSApplication.shared.terminate(nil) }
                .frame(maxWidth: .infinity)
        }
        .padding(12)
        .frame(width: 280)
    }
}
