// bat/Battery/BatteryMonitor.swift
import Foundation
import Combine

final class BatteryMonitor: ObservableObject {
    @Published var state: BatteryState = BatteryState(from: [:])
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.poll()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        if let newState = BatteryState.current() {
            state = newState
        }
    }
}
