import AppKit
import SwiftUI

@main
struct LidAwakeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(controller: appDelegate.controller)
        } label: {
            Image(systemName: appDelegate.controller.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = LidAwakeController()
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // `kill` and logout send SIGTERM/SIGINT/SIGHUP; restore sleep before exiting.
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.controller.restoreNormalSleep() }
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.restoreNormalSleep()
    }
}

private struct MenuContent: View {
    @Bindable var controller: LidAwakeController

    var body: some View {
        Toggle("Stay Awake with Lid Closed", isOn: Binding(
            get: { controller.isActive },
            set: { controller.setActive($0) }
        ))

        Text(controller.isActive
             ? "On: close the lid and the screen goes dark, but the Mac keeps running"
             : "Off: closing the lid puts the Mac to sleep")

        if let note = controller.statusNote {
            Text(note)
        }

        Divider()

        Picker("When Lid Closes", selection: $controller.lidCloseAction) {
            Text("Lock Screen").tag(LidCloseAction.lock)
            Text("Stay Unlocked").tag(LidCloseAction.stayUnlocked)
        }
        .pickerStyle(.inline)

        Divider()

        Picker("Turn Off on Battery Below", selection: $controller.batteryFloor) {
            Text("Never").tag(0)
            ForEach([10, 15, 20, 30], id: \.self) { Text("\($0)%").tag($0) }
        }

        if controller.hasOwnRule {
            Button("Remove Password-Free Permission…") { controller.removeOwnRule() }
        }

        Divider()

        Button("Quit LidAwake (Restores Normal Sleep)") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
