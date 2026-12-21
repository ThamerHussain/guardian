// StatusMenu.swift
// The menu-bar icon and its menu.

import AppKit

final class StatusMenu {

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let lock: LockController
    private weak var actions: AppController?
    private lazy var icon = MenuBarIcon(button: item.button)

    init(lock: LockController, actions: AppController) {
        self.lock = lock
        self.actions = actions
        item.isVisible = true
        refresh()
    }

    /// Rebuilds the menu and icon from the current state.
    func refresh() {
        let state = lock.state
        let shortcut = AppSettings.lockShortcut.label
        let menu = NSMenu()

        menu.addItem(label(state.title, image: appLogo()))
        menu.addItem(label("Guardian v\(AppInfo.version)", image: symbol("info.circle")))

        if state == .needsAccess {
            menu.addItem(.separator())
            if !Access.accessibility {
                menu.addItem(action("⚠️ Allow Accessibility Access…", #selector(AppController.grantAccessibility)))
            }
            if !Access.inputMonitoring {
                menu.addItem(action("⚠️ Allow Input Monitoring Access…", #selector(AppController.grantInputMonitoring)))
            }
        }

        menu.addItem(.separator())
        if state.isLocked {
            menu.addItem(action("Unlock with Touch ID  (\(shortcut))", #selector(AppController.toggleLock)))
            menu.addItem(label("Locked: press a key, then touch the sensor"))
        } else {
            menu.addItem(action("Lock Keyboard + Trackpad  (\(shortcut))", #selector(AppController.toggleLock)))
        }

        menu.addItem(.separator())
        menu.addItem(action("Change Shortcut…", #selector(AppController.changeShortcut)))
        let login = action("Launch on Startup", #selector(AppController.toggleLaunchAtLogin))
        login.state = LoginItem.isOn ? .on : .off
        menu.addItem(login)

        if AppSettings.auditEnabled {
            menu.addItem(.separator())
            menu.addItem(action("Show Audit Recordings", #selector(AppController.showRecordings)))
        }

        menu.addItem(.separator())
        menu.addItem(action("Settings…", #selector(AppController.openSettings), key: ","))
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Guardian", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)

        item.menu = menu
        updateIcon(for: state)
    }

    // MARK: – Icon

    private func updateIcon(for state: GuardState) {
        switch state {
        case .ready:        icon.show(locked: false)
        case .locked:       icon.show(locked: true)
        case .switching:    break               // keep what is showing until the state settles
        case .needsAccess:  setSymbol("exclamationmark.triangle.fill", state.title)
        case .failed:       setSymbol("xmark.circle.fill", state.title)
        }
    }

    private func setSymbol(_ name: String, _ description: String) {
        // A template image, so the system tints it like every other menu-bar icon.
        item.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: description)
        item.button?.image?.isTemplate = true
    }

    // MARK: – Menu items

    private func action(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        entry.target = actions
        return entry
    }

    private func label(_ title: String, image: NSImage? = nil) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        entry.isEnabled = false
        entry.image = image
        return entry
    }

    private func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    private func appLogo() -> NSImage? {
        guard let path = Bundle.main.path(forResource: "AppIcon", ofType: "icns"),
              let image = NSImage(contentsOfFile: path) else { return nil }
        image.size = NSSize(width: 16, height: 16)
        return image
    }
}
