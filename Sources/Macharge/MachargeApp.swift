import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var onTerminate: (() -> Void)?
    private var statusItem: NSStatusItem?
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        updateStatusItem()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .minimizeToTrayChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.updateStatusItem() }
        })
        observers.append(center.addObserver(forName: .hideMainWindow, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.hideMainWindow() }
        })
        observers.append(center.addObserver(forName: .showMainWindow, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.showMainWindow() }
        })
    }

    func applicationWillTerminate(_ notification: Notification) {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        onTerminate?()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !UserDefaults.standard.bool(forKey: "minimizeToTray")
    }

    private func updateStatusItem() {
        let enabled = UserDefaults.standard.bool(forKey: "minimizeToTray")
        if enabled {
            if statusItem == nil { createStatusItem() }
        } else if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    private func createStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            if let template = LucideIcon.images["battery-charging"]?.copy() as? NSImage {
                template.isTemplate = true
                template.size = NSSize(width: 18, height: 18)
                button.image = template
            } else {
                button.image = NSImage(systemSymbolName: "bolt.horizontal", accessibilityDescription: "MacPowerFlow")
            }
            button.toolTip = "MacPowerFlow"
        }
        let menu = NSMenu()
        let show = NSMenuItem(title: "Show MacPowerFlow", action: #selector(showMainWindow), keyEquivalent: "")
        let hide = NSMenuItem(title: "Hide to Menu Bar", action: #selector(hideMainWindow), keyEquivalent: "")
        let quit = NSMenuItem(title: "Quit MacPowerFlow", action: #selector(quitApp), keyEquivalent: "q")
        show.target = self
        hide.target = self
        quit.target = self
        menu.addItem(show)
        menu.addItem(hide)
        menu.addItem(.separator())
        menu.addItem(quit)
        item.menu = menu
        statusItem = item
    }

    @objc private func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && $0.title == "MacPowerFlow" }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            return
        }
        NSWorkspace.shared.open(Bundle.main.bundleURL)
    }

    @objc private func hideMainWindow() {
        for window in NSApp.windows where window.canBecomeMain && window.title == "MacPowerFlow" {
            window.orderOut(nil)
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

@main
struct MachargeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    init() {
        if CommandLine.arguments.contains("--self-test-isolation") {
            exit(SelfTest.runIsolationExercise())
        }
        if CommandLine.arguments.contains("--self-test-lid") {
            exit(SelfTest.runLidAwakeExercise())
        }
        if CommandLine.arguments.contains("--self-test-battery-isolation") {
            exit(SelfTest.runBatteryIsolationExercise())
        }
        if let index = CommandLine.arguments.firstIndex(of: "--self-test-hybrid") {
            let target = (index + 1 < CommandLine.arguments.count ? Double(CommandLine.arguments[index + 1]) : nil) ?? 5.0
            let seconds = (index + 2 < CommandLine.arguments.count ? Double(CommandLine.arguments[index + 2]) : nil) ?? 35.0
            exit(SelfTest.runHybridExercise(targetWatts: target, seconds: seconds))
        }
        if CommandLine.arguments.contains("--self-test") {
            exit(SelfTest.run())
        }
    }

    var body: some Scene {
        WindowGroup("MacPowerFlow", id: "main") {
            DashboardView(model: model)
                .onAppear {
                    appDelegate.onTerminate = {
                        model.shutdown()
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1260, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appInfo) {
                Button("About MacPowerFlow") {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: "MacPowerFlow",
                        .applicationVersion: "0.1.0",
                        .credits: NSAttributedString(
                            string: "Apple Silicon power-path telemetry and verified controls.\nResearch prototype for Mac14,7 on macOS 27.",
                            attributes: [.font: NSFont.systemFont(ofSize: 11)]
                        ),
                    ])
                }
            }
        }
    }
}
