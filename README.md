# LidAwake

Menu bar app: when on, closing the MacBook lid turns the screen off but the Mac keeps running.

## Build

    ./build.sh            # produces build/LidAwake.app
    open build/LidAwake.app

## How it works

Lid-close sleep can only be blocked by the kernel `SleepDisabled` flag (`pmset -a disablesleep 1`),
which needs root. The app runs `sudo -n /usr/bin/pmset -a disablesleep 0|1`, which works with no
password when a sudoers rule allows exactly those two commands. If no such rule exists, the first
toggle shows one admin prompt that installs `/etc/sudoers.d/lidawake`:

    <you> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1

`SleepDisabled` also disables macOS's low-battery and overheat emergency sleep, so while it is on
the app turns itself off at a battery floor (default 15%, on battery only) and at critical thermal
state. On lid close it saves the built-in panel brightness, sets it to 0 (private DisplayServices
framework) and restores it when the lid opens, the feature turns off, or the app quits.

The "When Lid Closes" menu picks what happens to the screen lock:

- **Lock Screen** locks immediately (private `SACLockScreenImmediate`) and turns the display off,
  so opening the lid shows the lock screen.
- **Stay Unlocked** (default) holds a `PreventUserIdleDisplaySleep` assertion while the lid is shut,
  because the idle display-sleep timer would otherwise lock the screen. It is released when the
  lid opens.

Either way the Mac keeps running; locking doesn't pause apps. Quitting the app, or SIGTERM/SIGINT/SIGHUP, restores normal sleep. A `kill -9` or crash
cannot; fix by hand with `sudo pmset -a disablesleep 0`.

## App icon

`scripts/make-icon.sh` renders the pixel-art icon from `scripts/make-icon.swift` into
`Resources/AppIcon.icns`. Every pixel is opaque on purpose: macOS 26+ shows full-bleed opaque
icons as a normal squircle, but shrinks icons with transparent edges into a gray frame.
