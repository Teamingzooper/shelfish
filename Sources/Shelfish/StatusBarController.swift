import AppKit
import SwiftUI

extension Notification.Name {
    /// Fires when the user presses spacebar while the popover is open. ShelfView
    /// listens for this and triggers Quick Look on the selected item.
    static let shelfishQuickLookKey = Notification.Name("ShelfishQuickLookKey")
}

/// Owns the menu-bar status item, the popover, and the drag-sensitive view.
/// Wires the view's drag/click callbacks to popover lifecycle.
@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let dragView: DragSensitiveStatusView
    let importer: ItemImporter
    let viewModel: ShelfViewModel
    private var keyMonitor: Any?
    private var globalHotkeyMonitor: Any?
    private var localHotkeyMonitor: Any?

    /// V key (keycode 9) with Cmd + Ctrl modifiers — the default hotkey for
    /// summoning the shelf from anywhere on the system.
    private static let hotkeyKeyCode: UInt16 = 9
    private static let hotkeyMods: NSEvent.ModifierFlags = [.command, .control]

    init(viewModel: ShelfViewModel) {
        self.viewModel = viewModel
        self.importer = ItemImporter(viewModel: viewModel)

        let thickness = NSStatusBar.system.thickness
        let item = NSStatusBar.system.statusItem(withLength: 28)
        self.statusItem = item

        let view = DragSensitiveStatusView(
            frame: NSRect(x: 0, y: 0, width: 28, height: thickness)
        )
        // Using `statusItem.view` (rather than `.button`) is what makes
        // the icon a true NSDraggingDestination — the modern button
        // wrapper does not expose drag callbacks for hover-to-open.
        item.view = view
        self.dragView = view

        let popover = NSPopover()
        popover.contentSize = NSSize(width: 360, height: 480)
        // .semitransient (not .transient) so dragging an item OUT of the
        // popover toward another app doesn't dismiss the popover mid-drag —
        // .transient closes on any outside event, including cursor traversal.
        popover.behavior = .semitransient
        // No animation: the drag must "flow" into the popover seamlessly.
        popover.animates = false
        let root = ShelfView(viewModel: viewModel, importer: importer)
            .modelContainer(SharedContainer.container)
        popover.contentViewController = NSHostingController(rootView: root)
        self.popover = popover

        super.init()

        popover.delegate = self

        view.onClick = { [weak self] in self?.togglePopover() }
        view.onDragEntered = { [weak self] in self?.openForDrag() }
        view.onDrop = { [weak self] pasteboard in
            guard let self else { return }
            // If the user drops directly on the icon (without ever entering
            // the popover), import here. Most users will drop inside the
            // popover, but this is a friendly fallback. The icon's
            // performDragOperation always returns true regardless, so the
            // file does not animate back even if the import is partial.
            self.importer.importItems(from: pasteboard)
        }

        registerGlobalHotkey()
    }

    func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func openForDrag() {
        guard !popover.isShown else { return }
        showPopover()
    }

    private func showPopover() {
        guard let anchor = statusItem.view else { return }
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        // Activate the app so key events flow to us reliably.
        NSApp.activate(ignoringOtherApps: true)
        installKeyMonitor()
    }

    // MARK: - Key monitor (Quick Look spacebar)

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            // 49 = spacebar.
            if self.popover.isShown && event.keyCode == 49 {
                NotificationCenter.default.post(name: .shelfishQuickLookKey, object: nil)
                return nil  // consume so the key doesn't beep / scroll / etc.
            }
            return event
        }
    }

    private func removeKeyMonitor() {
        if let m = keyMonitor {
            NSEvent.removeMonitor(m)
            keyMonitor = nil
        }
    }

    // MARK: - Global hotkey (⌘⌃V)

    /// Listens for the hotkey from anywhere — even when our app isn't focused.
    /// Local monitor handles the case where our own popover/Settings is key.
    /// Global monitor needs Accessibility permission to fire (System Settings →
    /// Privacy & Security → Accessibility); silent until granted.
    private func registerGlobalHotkey() {
        globalHotkeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return }
            if Self.matchesHotkey(event) {
                Task { @MainActor in self.togglePopover() }
            }
        }
        localHotkeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if Self.matchesHotkey(event) {
                self.togglePopover()
                return nil
            }
            return event
        }
    }

    private static func matchesHotkey(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        return event.keyCode == hotkeyKeyCode && mods == hotkeyMods
    }

    // MARK: - NSPopoverDelegate

    nonisolated func popoverDidClose(_ notification: Notification) {
        Task { @MainActor in
            self.removeKeyMonitor()
        }
    }

    // No deinit — controller lives for the app's lifetime; OS reclaims
    // event monitors on process exit.
}
