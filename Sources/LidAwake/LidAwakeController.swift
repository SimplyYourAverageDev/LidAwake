import Foundation
import Observation

/// Owns the on/off state and the safety guards.
///
/// Setting `SleepDisabled` also switches off macOS's own low-battery and overheat
/// emergency sleep, so while it's on this class turns it back off at a battery floor
/// and when the thermal state goes critical.
@MainActor
@Observable
final class LidAwakeController {
    /// Mirrors the kernel flag; re-read rather than trusted.
    private(set) var isActive = false
    private(set) var statusNote: String?
    private(set) var hasOwnRule = false

    /// Turn off below this battery percentage while on battery. 0 = never.
    var batteryFloor: Int {
        didSet { UserDefaults.standard.set(batteryFloor, forKey: "batteryFloor") }
    }

    private var monitor: Timer?
    private var lidWasClosed = false

    init() {
        batteryFloor = UserDefaults.standard.object(forKey: "batteryFloor") as? Int ?? 15
        refresh()

        NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isActive, ProcessInfo.processInfo.thermalState == .critical else { return }
                self.turnOff(note: "Turned off: Mac is overheating")
            }
        }
    }

    func setActive(_ on: Bool) {
        on ? turnOn() : turnOff(note: nil)
    }

    func removeOwnRule() {
        statusNote = PowerSystem.removeRule()
        refresh()
    }

    /// Restores normal sleep; called on quit.
    func restoreNormalSleep() {
        guard PowerSystem.isSleepDisabled else { return }
        PowerSystem.setSleepDisabledWithoutPrompt(false)
    }

    // MARK: Private

    private func turnOn() {
        if let battery = PowerSystem.battery(), battery.isOnBattery, battery.percent <= batteryFloor {
            statusNote = "Battery is at \(battery.percent)%, below your \(batteryFloor)% floor"
            return
        }
        statusNote = nil
        if !PowerSystem.setSleepDisabledWithoutPrompt(true) {
            // No NOPASSWD rule yet: install ours once (also sets the flag).
            statusNote = PowerSystem.installRuleAndDisableSleep()
        }
        refresh()
        if !isActive && statusNote == nil {
            statusNote = "macOS didn't accept the change"
        }
    }

    private func turnOff(note: String?) {
        if PowerSystem.isSleepDisabled && !PowerSystem.setSleepDisabledWithoutPrompt(false) {
            statusNote = "Couldn't restore sleep. Run: sudo pmset -a disablesleep 0"
        } else {
            statusNote = note
        }
        refresh()
    }

    private func refresh() {
        isActive = PowerSystem.isSleepDisabled
        hasOwnRule = FileManager.default.fileExists(atPath: PowerSystem.sudoersPath)
        isActive ? startMonitoring() : stopMonitoring()
    }

    private func startMonitoring() {
        guard monitor == nil else { return }
        lidWasClosed = PowerSystem.isLidClosed
        monitor = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func stopMonitoring() {
        monitor?.invalidate()
        monitor = nil
    }

    private func tick() {
        // Something else (Terminal, another app) may have cleared the flag.
        guard PowerSystem.isSleepDisabled else {
            refresh()
            return
        }

        if let battery = PowerSystem.battery(), battery.isOnBattery, battery.percent <= batteryFloor {
            turnOff(note: "Turned off at \(battery.percent)% battery")
            return
        }

        // The panel normally goes dark on its own when the lid shuts; this makes sure.
        // Skipped with an external display so a clamshell setup isn't blanked.
        let lidClosed = PowerSystem.isLidClosed
        if lidClosed && !lidWasClosed && !PowerSystem.hasExternalDisplay {
            PowerSystem.displaySleepNow()
        }
        lidWasClosed = lidClosed
    }
}
