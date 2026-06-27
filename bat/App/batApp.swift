// bat/App/batApp.swift
import SwiftUI

@main
struct batApp: App {
    @StateObject private var monitor  = BatteryMonitor()
    @StateObject private var client   = HelperClient()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(monitor)
                .environmentObject(client)
                .environmentObject(settings)
                .onAppear { onFirstAppear() }
        } label: {
            BatteryMenuBarLabel(state: monitor.state)
        }
        .menuBarExtraStyle(.window)
    }

    private func onFirstAppear() {
        monitor.start()
        client.connect()
        client.checkAndUpdateIfNeeded()
        // Re-apply stored charge settings (SMC resets on reboot)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            client.setChargeLimit(UInt8(settings.chargeLimit))
            if settings.dischargeMode {
                client.setDischargeMode(true)
            }
        }
    }
}
