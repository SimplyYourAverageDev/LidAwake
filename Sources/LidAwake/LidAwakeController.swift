import Foundation
import Observation
import os

private let log = Logger(subsystem: "com.andrewzhuang.LidAwake", category: "lid")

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

    /// Brightness to restore when the lid opens. Persisted so a crash while the lid
    /// is shut doesn't leave the panel stuck at zero on the next launch.
    private var brightnessBeforeLidClose: Float? {
        get { UserDefaults.standard.object(forKey: "brightnessBeforeLidClose") as? Float }
        set { UserDefaults.standard.set(newValue, forKey: "brightnessBeforeLidClose") }
    }

    init() {
        batteryFloor = UserDefaults.standard.object(forKey: "batteryFloor") as? Int ?? 15
        if !PowerSystem.isLidClosed { restoreBrightness() }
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
        restoreBrightness()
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
        restoreBrightness()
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
        monitor = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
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
            restoreBrightness()
            refresh()
            return
        }

        if let battery = PowerSystem.battery(), battery.isOnBattery, battery.percent <= batteryFloor {
            turnOff(note: "Turned off at \(battery.percent)% battery")
            return
        }

        let lidClosed = PowerSystem.isLidClosed
        if lidClosed && !lidWasClosed {
            dimForClosedLid()
        } else if lidClosed {
            // macOS (e.g. auto-brightness) can raise it again; keep it at zero.
            if let current = PowerSystem.builtinBrightness(), current > 0.001 {
                log.notice("brightness crept back to \(current, privacy: .public); re-zeroing")
                PowerSystem.setBuiltinBrightness(0)
            }
        } else if lidWasClosed {
            log.notice("lid opened")
            restoreBrightness()
        }
        lidWasClosed = lidClosed
    }

    /// With SleepDisabled set, closing the lid leaves the panel lit, so turn the
    /// backlight down to zero and ask for display sleep as well.
    private func dimForClosedLid() {
        let current = PowerSystem.builtinBrightness()
        if brightnessBeforeLidClose == nil, let current {
            brightnessBeforeLidClose = current
        }
        let zeroed = PowerSystem.setBuiltinBrightness(0)
        log.notice("lid closed; brightness was \(current ?? -1, privacy: .public), set to 0 ok=\(zeroed, privacy: .public)")
        // Skipped with an external display so a clamshell setup isn't blanked.
        if !PowerSystem.hasExternalDisplay {
            PowerSystem.displaySleepNow()
        }
    }

    private func restoreBrightness() {
        guard let saved = brightnessBeforeLidClose else { return }
        let ok = PowerSystem.setBuiltinBrightness(saved)
        log.notice("restored brightness to \(saved, privacy: .public) ok=\(ok, privacy: .public)")
        if ok { brightnessBeforeLidClose = nil }
    }
}
