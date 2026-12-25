import AppKit
import SwiftUI

final class FullWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@main final class Kerlip: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let desk = Desk()
    private var main: NSWindow!
    private var overlay: FullWindow?
    private var status: NSStatusItem?
    private var monitors = [NSObjectProtocol]()
    private var keys: Any?
    private var activity: NSObjectProtocol?
    private var display: CGDirectDisplayID?
    private var screenBounds = CGRect.zero

    static func main() {
        let app = NSApplication.shared
        let delegate = Kerlip()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named:.aqua)
        makeMenu()
        let rect = NSRect(origin:.zero,size:Dashboard.size)
        main = NSWindow(contentRect:rect,styleMask:[.titled,.closable,.miniaturizable],
                        backing:.buffered,defer:false)
        main.title = "Kerlip"
        main.isReleasedWhenClosed = false
        main.titlebarAppearsTransparent = true
        main.titleVisibility = .visible
        main.isMovableByWindowBackground = true
        main.backgroundColor = NSColor(Color.desktop)
        main.delegate = self
        let host = NSHostingView(rootView:Dashboard(desk:desk).ignoresSafeArea())
        host.sizingOptions = []
        main.contentView = host
        main.setContentSize(Dashboard.size)
        main.center()
        desk.changed = { [weak self] from,to in self?.stateChanged(from,to) }
        keys = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            if let self, event.keyCode == 49, self.desk.stage == .practice, self.desk.hybrid,
               !event.isARepeat, event.modifierFlags.intersection([.command,.option,.control]).isEmpty {
                self.desk.calibrate(centerOnly:true)
                return nil
            }
            if let self, event.keyCode == 53, self.desk.stage.overlay || self.desk.stage == .live {
                self.desk.dismiss()
                return nil
            }
            return event
        }
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            monitors.append(nc.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
                self?.desk.stop("Sesi dihentikan semasa Mac dikunci atau tidur.")
            })
        }
        NotificationCenter.default.addObserver(self,selector:#selector(displayChanged),
                                               name:NSApplication.didChangeScreenParametersNotification,object:nil)
        showMain()
    }
    @objc private func displayChanged() {
        guard desk.stage != .idle else { return }
        guard let id = NSScreen.laptop?.displayID, id == display, CGDisplayBounds(id) == screenBounds else {
            desk.stop("Paparan berubah. Mulakan semula untuk kalibrasi baharu.")
            return
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) { desk.refreshPermissions() }
    func applicationDidResignActive(_ notification: Notification) {
        if desk.stage.overlay { desk.leaveOverlay() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        returnToDashboard()
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        desk.stage != .live
    }
    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === main { desk.stop() }
    }
    func applicationWillTerminate(_ notification: Notification) {
        desk.changed = nil
        desk.stop()
        for token in monitors { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        if let keys { NSEvent.removeMonitor(keys) }
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
    }
    @objc private func returnToDashboard() {
        desk.dismiss()
        showMain()
    }
    @objc private func recalibrate() {
        if desk.stage == .live { desk.pause("Kawalan dijeda.") }
        if desk.stage == .calibrating || desk.stage == .centering { desk.leaveOverlay() }
        showMain()
        desk.recalibrate()
    }
    @objc private func stopCamera() {
        desk.stop()
        showMain()
    }
    private func showMain(focus:Bool = true) {
        if main.isMiniaturized { main.deminiaturize(nil) }
        if focus { NSApp.activate(ignoringOtherApps:true); main.makeKeyAndOrderFront(nil) }
        else { main.orderFront(nil) }
    }
    private func stateChanged(_ old: Stage,_ stage: Stage) {
        if stage == .starting {
            display = NSScreen.laptop?.displayID
            screenBounds = display.map { CGDisplayBounds($0) } ?? .zero
        }
        if stage.overlay && !old.overlay {
            guard let screen = NSScreen.laptop else {
                DispatchQueue.main.async { [weak self] in self?.desk.stop("Skrin MacBook tidak ditemui.") }
                return
            }
            let window = FullWindow(contentRect:screen.frame,styleMask:.borderless,backing:.buffered,defer:false)
            window.isReleasedWhenClosed = false
            window.isOpaque = true
            window.backgroundColor = NSColor(Color.desktop)
            window.level = .statusBar
            window.collectionBehavior = [.fullScreenAuxiliary,.moveToActiveSpace]
            let host = NSHostingView(rootView:FullScreen(desk:desk))
            host.sizingOptions = []
            window.contentView = host
            window.setFrame(screen.frame,display:true)
            overlay = window
            window.makeKeyAndOrderFront(nil)
        } else if !stage.overlay && old.overlay {
            overlay?.orderOut(nil)
            overlay = nil
            if NSApp.isActive { main.makeKeyAndOrderFront(nil) }
        }
        if stage == .live {
            main.orderOut(nil)
            NSApp.hide(nil)
        } else if old == .live {
            NSApp.unhideWithoutActivation()
            showMain(focus:false)
        }
        if stage == .idle {
            if let status { NSStatusBar.system.removeStatusItem(status); self.status = nil }
            if let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil }
        } else {
            if activity == nil {
                activity = ProcessInfo.processInfo.beginActivity(options:[.userInitiatedAllowingIdleSystemSleep,.latencyCritical],reason:"Kerlip camera session")
            }
            updateStatus()
        }
    }
    private func makeMenu() {
        let menu = NSMenu()
        let item = menu.addItem(withTitle:"Kerlip",action:nil,keyEquivalent:"")
        let submenu = NSMenu(title:"Kerlip")
        submenu.addItem(withTitle:"Tentang Kerlip",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        submenu.addItem(.separator())
        submenu.addItem(withTitle:"Tunjuk Kerlip",action:#selector(returnToDashboard),keyEquivalent:"1").target = self
        submenu.addItem(withTitle:"Kalibrasi semula",action:#selector(recalibrate),keyEquivalent:"r").target = self
        submenu.addItem(withTitle:"Matikan kamera",action:#selector(stopCamera),keyEquivalent:"k").target = self
        submenu.addItem(.separator())
        submenu.addItem(withTitle:"Keluar daripada Kerlip",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        item.submenu = submenu
        let window = menu.addItem(withTitle:"Tetingkap",action:nil,keyEquivalent:"")
        let windowMenu = NSMenu(title:"Tetingkap")
        windowMenu.addItem(withTitle:"Kecilkan",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windowMenu.addItem(withTitle:"Tutup",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        window.submenu = windowMenu
        NSApp.mainMenu = menu
    }
    private func updateStatus() {
        if status == nil { status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength) }
        let live = desk.stage == .live
        status?.button?.image = NSImage(systemSymbolName:live ? "eye.fill" : "eye",accessibilityDescription:"Kerlip")
        status?.button?.toolTip = live ? "Kerlip • Kawalan aktif" : "Kerlip • Pratonton"
        let menu = NSMenu()
        if live {
            menu.addItem(withTitle:desk.keyAvailable ? "Jeda dengan ⌃⌥K atau trackpad" : "Jeda dengan trackpad",action:nil,keyEquivalent:"")
        }
        menu.addItem(withTitle:live ? "Jeda kawalan" : "Tunjuk Kerlip",action:#selector(returnToDashboard),keyEquivalent:"").target = self
        menu.addItem(withTitle:"Kalibrasi semula",action:#selector(recalibrate),keyEquivalent:"").target = self
        menu.addItem(withTitle:"Matikan kamera",action:#selector(stopCamera),keyEquivalent:"").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle:"Keluar daripada Kerlip",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        status?.menu = menu
    }
}
