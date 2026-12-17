import Foundation
import IOKit.ps

/// Tracks Low Power Mode and battery vs. AC power so effects can back off.
final class PowerMonitor {
    var onChange: (() -> Void)?

    private var timer: Timer?
    private var lastState: Bool?

    var isLowPowerMode: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    var isOnBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        else { return false }
        return type == kIOPSBatteryPowerValue
    }

    var shouldConservePower: Bool { isLowPowerMode || isOnBattery }

    func start() {
        lastState = shouldConservePower
        NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in self?.check() }

        // Plugging/unplugging is cheap to poll and avoids C run-loop callbacks.
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.check() }
    }

    private func check() {
        let state = shouldConservePower
        guard state != lastState else { return }
        lastState = state
        onChange?()
    }
}
