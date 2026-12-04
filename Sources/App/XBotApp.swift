import AppKit
import SwiftUI

@main
struct XBotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
        }
        .defaultSize(width: Theme.windowWidth, height: Theme.windowHeight)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建助手") {
                    store.createBot()
                }
                .keyboardShortcut("n", modifiers: [.command])
            }
            CommandMenu("外观") {
                ForEach(AppearancePreference.allCases) { mode in
                    Button {
                        store.appearance = mode
                    } label: {
                        if store.appearance == mode {
                            Text("✓ \(mode.label)")
                        } else {
                            Text(mode.label)
                        }
                    }
                }
            }
        }
        Settings {
            SettingsView()
                .environmentObject(store)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    override init() {
        super.init()
        // Milliseconds. AppKit default is ~1000; must be set before the tooltip manager starts.
        UserDefaults.standard.set(200, forKey: "NSInitialToolTipDelay")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        let stored = UserDefaults.standard.string(forKey: "xbot.appearance") ?? ""
        let preference = AppearancePreference(rawValue: stored) ?? .system
        AppStore.applyAppAppearance(preference)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
