import AppKit

/// Opens the unified Needle 2 companion window on the Now Playing tab (or a target tab).
final class MainWindowController {
    static let shared = MainWindowController()

    func show() {
        SettingsWindowController.shared.show(tab: 0)
    }

    func show(tab: Int) {
        SettingsWindowController.shared.show(tab: tab)
    }
}
