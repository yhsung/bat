// AppSettings.swift
import SwiftUI
import ServiceManagement

final class AppSettings: ObservableObject {
    @AppStorage("chargeLimit")  var chargeLimit:  Double = 80
    @AppStorage("dischargeMode") var dischargeMode: Bool   = false
    @AppStorage("launchAtLogin") var launchAtLogin: Bool   = false

    func applyLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Non-fatal: login item state can't always be changed (e.g., managed devices)
        }
    }
}
