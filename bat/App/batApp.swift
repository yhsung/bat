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
        // Task 9 will wire up helper connection and battery monitoring here
    }
}
