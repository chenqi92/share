import SwiftUI
import AppKit
import MeshDropKit

final class MeshDropAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard ProcessInfo.processInfo.environment["MESHDROP_SCREENSHOT"] != "1" else { return }
        NSWindow.allowsAutomaticWindowTabbing = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            Task { @MainActor in
                Self.ensureMainWindowVisible()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            Task { @MainActor in
                Self.ensureMainWindowVisible()
            }
        }
        return true
    }

    @MainActor
    static func configureSeamlessChrome(_ window: NSWindow) {
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.styleMask.insert(.fullSizeContentView)
        window.isMovableByWindowBackground = false
        window.backgroundColor = .clear
    }

    @MainActor
    static func ensureMainWindowVisible() {
        NSApp.activate(ignoringOtherApps: true)
        if let existing = NSApp.windows.first(where: { $0.canBecomeMain && ($0.title == "MeshDrop" || $0.frame.width >= 800) }) {
            configureSeamlessChrome(existing)
            existing.makeKeyAndOrderFront(nil)
            return
        }
        if let mainMenu = NSApp.mainMenu {
            for topItem in mainMenu.items {
                if let submenu = topItem.submenu,
                   let winItem = submenu.items.first(where: { $0.title == "MeshDrop" && $0.action != nil }) {
                    NSApp.sendAction(winItem.action!, to: winItem.target, from: winItem)
                    break
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            NSApp.activate(ignoringOtherApps: true)
            if let win = NSApp.windows.first(where: { $0.canBecomeMain }) {
                configureSeamlessChrome(win)
                win.makeKeyAndOrderFront(nil)
            }
        }
    }
}

@main
struct MeshDropMacApp: App {
    @NSApplicationDelegateAdaptor(MeshDropAppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()
    @StateObject private var gateway = GatewayService()

    init() {
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
        MeshDropFont.register()
        DispatchQueue.main.async {
            ScreenshotRunner.runIfRequested()
        }
    }

    var body: some Scene {
        Window("MeshDrop", id: "main") {
            AppShell()
                .environmentObject(state)
                .environmentObject(gateway)
                .preferredColorScheme(nil)
                .onAppear {
                    ShareEngine.shared.start()
                    IncomingNotifier.startShared(engine: ShareEngine.shared)
                    gateway.startIfEnabled()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(String(localized: "sidebar.nav.settings")) {
                    state.tab = .settings
                    MeshDropAppDelegate.ensureMainWindowVisible()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(after: .appInfo) {
                Button("menu.pairNewDevice") {
                    state.tab = .pairing
                    MeshDropAppDelegate.ensureMainWindowVisible()
                }
                .keyboardShortcut("p", modifiers: [.option, .shift])
            }
        }

        MenuBarExtra {
            MenuBarDropdown()
                .environmentObject(state)
        } label: {
            Image(nsImage: MeshDropMacApp.menuBarIcon)
        }
        .menuBarExtraStyle(.window)
    }

    static var menuBarIcon: NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size)
        img.lockFocus()
        defer { img.unlockFocus() }

        let stroke = NSColor.labelColor
        stroke.setStroke()
        let lw: CGFloat = 1.4

        let lefRect  = NSRect(x: 1, y: 4, width: 9, height: 9)
        let rightRect = NSRect(x: 8, y: 4, width: 9, height: 9)
        NSBezierPath(ovalIn: lefRect).lineWidth = lw
        NSBezierPath(ovalIn: lefRect).stroke()
        NSBezierPath(ovalIn: rightRect).lineWidth = lw
        NSBezierPath(ovalIn: rightRect).stroke()

        NSColor(MeshDropColor.accent).setFill()
        NSBezierPath(ovalIn: NSRect(x: 7.5, y: 7.5, width: 3, height: 3)).fill()

        return img
    }
}
