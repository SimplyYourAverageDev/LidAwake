import AppKit
import CoreGraphics
import IOKit
import IOKit.ps

/// Thin wrappers over the macOS power APIs this app needs.
///
/// Lid-close sleep can only be blocked by the kernel's `SleepDisabled` flag, which is
/// written by `pmset -a disablesleep 1` as root. Power assertions (caffeinate) don't help.
enum PowerSystem {
    static let sudoersPath = "/etc/sudoers.d/lidawake"

    // MARK: Reading state

    /// The kernel flag that keeps the Mac awake with the lid closed.
    static var isSleepDisabled: Bool { rootDomainBool("SleepDisabled") ?? false }

    static var isLidClosed: Bool { rootDomainBool("AppleClamshellState") ?? false }

    static var hasExternalDisplay: Bool {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return false }
        return ids.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    struct Battery {
        let percent: Int
        let isOnBattery: Bool
    }

    static func battery() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }

        for source in sources {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  desc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            let onBattery = desc[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
            return Battery(percent: current * 100 / max, isOnBattery: onBattery)
        }
        return nil
    }

    // MARK: Changing state

    /// Sets the flag through `sudo -n`, which succeeds only if a NOPASSWD sudoers rule
    /// covers this exact command (ours, or e.g. Amphetamine's Power Protect rule).
    @discardableResult
    static func setSleepDisabledWithoutPrompt(_ disabled: Bool) -> Bool {
        run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", disabled ? "1" : "0"])
    }

    /// Shows one admin prompt that installs a sudoers rule allowing exactly
    /// `pmset -a disablesleep 0` and `pmset -a disablesleep 1`, then sets the flag.
    /// Returns an error message, or nil on success.
    static func installRuleAndDisableSleep() -> String? {
        let user = NSUserName()
        guard user.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else {
            return "Unsupported username for sudoers: \(user)"
        }
        let rule = "\(user) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
        // Everything runs as root inside a fresh 0700 temp dir, so nothing user-writable
        // can be swapped in between the visudo check and the install.
        let script = """
        set -e
        d=$(/usr/bin/mktemp -d /tmp/lidawake.XXXXXX)
        trap '/bin/rm -rf "$d"' EXIT
        /usr/bin/printf '%s\\n' '\(rule)' > "$d/rule"
        /usr/sbin/visudo -cqf "$d/rule"
        /usr/bin/install -m 0440 -o root -g wheel "$d/rule" \(sudoersPath)
        /usr/bin/pmset -a disablesleep 1
        """
        return runAsAdmin(script, prompt: "LidAwake needs one-time permission to switch lid-close sleep on and off.")
    }

    /// Removes the sudoers rule this app installed. Returns an error message, or nil on success.
    static func removeRule() -> String? {
        runAsAdmin("/bin/rm -f \(sudoersPath)", prompt: "LidAwake wants to remove its sleep permission rule.")
    }

    /// Turns the display off now. Needs no privileges.
    static func displaySleepNow() {
        run("/usr/bin/pmset", ["displaysleepnow"])
    }

    // MARK: Helpers

    private static func rootDomainBool(_ key: String) -> Bool? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
        return value as? Bool
    }

    @discardableResult
    private static func run(_ path: String, _ args: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    private static func runAsAdmin(_ shell: String, prompt: String) -> String? {
        func quoted(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        let source = "do shell script \(quoted(shell)) with prompt \(quoted(prompt)) with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard let error else { return nil }
        if error[NSAppleScript.errorNumber] as? Int == -128 { return "Cancelled" }
        return error[NSAppleScript.errorMessage] as? String ?? "Admin command failed"
    }
}
