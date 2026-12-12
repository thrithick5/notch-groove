import AppKit
import Combine
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppModel.shared.refreshTrialState()
        applyAppearanceMode(AppModel.shared.settings.appearanceMode)

        MusicMonitor.shared.start()
        Hardware.shared.start()
        WeatherService.shared.start()
        CalendarService.shared.start()
        IslandController.shared.start()
        DesktopController.shared.start()
        LockScreenController.shared.start()
        BeatGlowController.shared.start()
        PermissionsManager.shared.refreshAll()

        if UpdateManager.shared.automaticUpdates {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                UpdateManager.shared.checkForUpdates()
            }
        }

        setupStatusItem()
        setupMainMenu()

        AppModel.shared.settings.$appearanceMode
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] mode in self?.applyAppearanceMode(mode) }
            .store(in: &bag)

        AppModel.shared.settings.$launchAtLogin
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in self?.applyLoginItem(enabled) }
            .store(in: &bag)

        AppModel.shared.$track
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusIcon() }
            .store(in: &bag)

        NSApp.setActivationPolicy(.accessory)
        if !UserDefaults.standard.bool(forKey: "needle.setupDone") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                SetupWindowController.shared.show()
            }
        }
    }

    private func applyAppearanceMode(_ mode: Int) {
        switch mode {
        case 0:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        case 1:
            NSApp.appearance = NSAppearance(named: .aqua)
        default:
            NSApp.appearance = nil
        }
    }

    @objc func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show(tab: 0)
        return true
    }

    @objc func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: Main menu

    private func setupMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)

        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "About NotchGroove",
                                   action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                                   keyEquivalent: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Open NotchGroove", #selector(openHome), "0"))
        appMenu.addItem(item("Set Up Your Player…", #selector(openSetup), ""))
        appMenu.addItem(item("Settings…", #selector(openSettings), ","))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide NotchGroove", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(item("Quit NotchGroove", #selector(quit), "q"))
        appItem.submenu = appMenu

        let windowItem = NSMenuItem()
        main.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: ""))
        windowItem.submenu = windowMenu

        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }

    func applicationWillTerminate(_ notification: Notification) {
        CameraMirrorController.shared.stopSession()
        DesktopController.shared.stop()
        LockScreenController.shared.stop()
        ScreenKeepAwake.shared.releaseAll()
    }

    // MARK: Menu bar

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = Self.recordImage()
            button.toolTip = "NotchGroove"
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        rebuildMenu()
    }

    private func updateStatusIcon() {
        // The record spins while music plays: a subtle alpha shift is enough
        // for a menu bar image, and stays out of the way.
        statusItem?.button?.appearsDisabled = AppModel.shared.track.isEmpty
    }

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func rebuildMenu() {
        guard let menu = statusItem.menu else { return }
        menu.removeAllItems()
        let model = AppModel.shared

        if model.track.isEmpty {
            let item = NSMenuItem(title: "Nothing playing", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        } else {
            let title = NSMenuItem(title: model.track.title, action: nil, keyEquivalent: "")
            title.isEnabled = false
            let sourceLabel: String = {
                if model.track.source == .browser {
                    return model.track.sourceName.isEmpty ? model.track.source.displayName : model.track.sourceName
                }
                return model.track.source.displayName
            }()
            let subtitleText = model.track.artist.isEmpty ? sourceLabel : "\(model.track.artist) — \(sourceLabel)"
            let sub = NSMenuItem(title: subtitleText, action: nil, keyEquivalent: "")
            sub.isEnabled = false
            menu.addItem(title)
            menu.addItem(sub)
        }

        menu.addItem(.separator())

        menu.addItem(item("Play / Pause", #selector(playPause), " "))
        menu.addItem(item("Next", #selector(nextTrack), "l"))
        menu.addItem(item("Previous", #selector(prevTrack), "j"))

        menu.addItem(.separator())

        menu.addItem(item("Open NotchGroove", #selector(openHome), "0"))
        menu.addItem(item("Open the island", #selector(openIsland), "o"))

        let styles = NSMenu()
        for (i, name) in DesktopStyleName.all.enumerated() {
            let mi = item(name, #selector(pickDesktopStyle(_:)), "")
            mi.tag = i
            mi.state = model.settings.desktopStyle == i ? .on : .off
            styles.addItem(mi)
        }
        let styleItem = NSMenuItem(title: "Desktop", action: nil, keyEquivalent: "")
        styleItem.submenu = styles
        menu.addItem(styleItem)

        let lyricMenu = NSMenu()
        for (i, name) in LyricStyleName.all.enumerated() {
            let mi = item(name, #selector(pickLyricStyle(_:)), "")
            mi.tag = i
            mi.state = model.settings.lyricStyle == i ? .on : .off
            lyricMenu.addItem(mi)
        }
        let lyricItem = NSMenuItem(title: "Words", action: nil, keyEquivalent: "")
        lyricItem.submenu = lyricMenu
        menu.addItem(lyricItem)

        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(openSettings), ","))
        menu.addItem(item("Lock Screen", #selector(showLock), ""))

        menu.addItem(.separator())
        menu.addItem(item("Quit NotchGroove", #selector(quit), "q"))
    }

    private func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
        mi.target = self
        return mi
    }

    private static func recordImage() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.black.setStroke()
        let outer = NSBezierPath(ovalIn: NSRect(x: 1.5, y: 1.5, width: 15, height: 15))
        outer.lineWidth = 1.5
        outer.stroke()
        let inner = NSBezierPath(ovalIn: NSRect(x: 6.6, y: 6.6, width: 4.8, height: 4.8))
        inner.lineWidth = 1.5
        inner.stroke()
        let dot = NSBezierPath(ovalIn: NSRect(x: 8.2, y: 8.2, width: 1.6, height: 1.6))
        dot.fill()
        image.unlockFocus()
        image.isTemplate = true
        return image
    }

    // MARK: Actions

    @objc private func playPause() { MusicMonitor.shared.send(.playPause) }
    @objc private func nextTrack() { MusicMonitor.shared.send(.next) }
    @objc private func prevTrack() { MusicMonitor.shared.send(.previous) }

    @objc private func openHome() { MainWindowController.shared.show() }
    @objc private func openSetup() { SetupWindowController.shared.show() }

    @objc private func openIsland() {
        IslandController.shared.open()
    }

    @objc private func pickDesktopStyle(_ sender: NSMenuItem) {
        AppModel.shared.settings.desktopStyle = sender.tag
        AppModel.shared.settings.desktopEnabled = true
    }

    @objc private func pickLyricStyle(_ sender: NSMenuItem) {
        AppModel.shared.settings.lyricStyle = sender.tag
    }

    @objc private func openSettings() { SettingsWindowController.shared.show(tab: 0) }
    @objc private func showLock() { LockScreenController.shared.showOverlayPreview() }
    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Login item

    private func applyLoginItem(_ enabled: Bool) {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            // Gracefully skip SMAppService when running outside a .app bundle (e.g. CLI test binary).
            return
        }
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            // Best-effort registration without crashing if restricted by system policy.
        }
    }
}
