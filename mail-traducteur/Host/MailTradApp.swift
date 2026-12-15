import AppKit
import Carbon
import SwiftUI

@main
struct MailTradApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let coordinator = TranslationCoordinator()
    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private var autoItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        createStatusItem()
        createWindow()
        coordinator.start()
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)), forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
        showWindow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWindow() }
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    private func createWindow() {
        let controller = NSHostingController(rootView: SettingsView(coordinator: coordinator))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 740), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "MailTrad"
        window.contentViewController = controller
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        self.window = window
    }

    private func createStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let image = NSImage(systemSymbolName: "character.bubble", accessibilityDescription: "MailTrad") {
            image.isTemplate = true
            item.button?.image = image
        } else { item.button?.title = "MT" }
        item.button?.toolTip = "MailTrad • traduction Apple Mail"
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(menuItem("Ouvrir MailTrad…", #selector(openSettings)))
        menu.addItem(menuItem("Ouvrir Mail", #selector(openMail)))
        menu.addItem(.separator())
        autoItem = menuItem("Traduction automatique", #selector(toggleAutomatic))
        if let autoItem { menu.addItem(autoItem) }
        menu.addItem(menuItem("Afficher l’original / la traduction", #selector(toggleLast)))
        menu.addItem(menuItem("Réessayer le dernier message", #selector(retry)))
        menu.addItem(menuItem("Vider le cache local", #selector(clearCache)))
        menu.addItem(.separator())
        menu.addItem(menuItem("Quitter MailTrad", #selector(quit)))
        item.menu = menu
        statusItem = item
    }

    private func menuItem(_ title: String, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        autoItem?.state = coordinator.settings.automatic ? .on : .off
    }

    @objc private func openSettings() { showWindow() }
    @objc private func openMail() { coordinator.openMail() }
    @objc private func toggleAutomatic() {
        var settings = coordinator.settings
        settings.automatic.toggle()
        coordinator.update(settings)
    }
    @objc private func toggleLast() { coordinator.toggleLast() }
    @objc private func retry() { coordinator.retryLast() }
    @objc private func clearCache() { coordinator.clearCache() }
    @objc private func quit() { NSApp.terminate(nil) }

    private func showWindow() {
        coordinator.refreshLoginStatus()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func handleGetURLEvent(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard let value = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let url = URL(string: value) else { return }
        handle(url)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { handle(url) }
    }

    private func handle(_ url: URL) {
        guard url.scheme?.lowercased() == "mailtrad", url.host?.lowercased() == "toggle",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        var query: [String: String] = [:]
        for item in components.queryItems ?? [] { if let value = item.value { query[item.name] = value } }
        guard let key = query["key"], let variant = query["variant"] else { return }
        window?.orderOut(nil)
        coordinator.toggle(key: key, variant: variant)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.mail").first?.activate(options: [])
        }
    }
}
