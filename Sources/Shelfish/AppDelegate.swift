import AppKit
import SwiftUI
import SwiftData

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusController: StatusBarController?
    private var shelfLifeManager: ShelfLifeManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide from Dock and Cmd-Tab — pure menu-bar app.
        NSApp.setActivationPolicy(.accessory)

        // (Directory creation happens lazily inside SharedContainer so it
        // beats both this delegate AND the Settings scene's first read.)
        let context = SharedContainer.container.mainContext
        let viewModel = ShelfViewModel(context: context)

        statusController = StatusBarController(viewModel: viewModel)

        shelfLifeManager = ShelfLifeManager(viewModel: viewModel)
        shelfLifeManager?.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        shelfLifeManager?.stop()
    }

    /// Re-show the popover if the user re-launches while the app is already running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusController?.togglePopover()
        return true
    }
}
