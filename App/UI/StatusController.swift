import AppKit
import SwiftUI

/// Owns the menu bar item and the popover that hangs from it.
///
/// - When a known card and drive are both present, the popover opens by itself and closes
///   again after a few seconds without interaction.
/// - Once a copy starts it grows and stays until you minimise it (click outside or the
///   minimise button). Clicking the menu bar icon brings it back.
@MainActor
final class StatusController: NSObject, NSPopoverDelegate {
    private let model: AppModel
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private var autoCloseTimer: Timer?
    private var openedAutomatically = false
    private var isHovering = false
    var openSettings: () -> Void = {}

    init(model: AppModel) {
        self.model = model
        super.init()

        if let button = statusItem.button {
            button.image = MenuBarIcon.image(for: .idle)
            button.target = self
            button.action = #selector(togglePopover)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        let root = PopoverRoot(
            model: model,
            onSettings: { [weak self] in self?.close(); self?.openSettings() },
            onMinimise: { [weak self] in self?.close() },
            onInteraction: { [weak self] in self?.userInteracted() },
            onHover: { [weak self] hovering in self?.hoverChanged(hovering) }
        )
        let host = NSHostingController(rootView: root)
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host

        model.isPopoverShown = { [weak self] in self?.popover.isShown ?? false }
        model.onBothReady = { [weak self] in self?.show(automatically: true) }
        model.onIconChange = { [weak self] in self?.refreshIcon() }
    }

    var isShown: Bool { popover.isShown }


    func refreshIcon() {
        statusItem.button?.image = MenuBarIcon.image(for: model.iconState)
        // A copy started from the compact view: stop the auto-close countdown.
        if model.session != nil || model.wipe != nil { cancelAutoClose() }
    }

    @objc private func togglePopover() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
            return
        }
        popover.isShown ? close() : show(automatically: false)
    }

    func show(automatically: Bool) {
        guard let button = statusItem.button else { return }
        openedAutomatically = automatically
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        if automatically {
            scheduleAutoClose()
        } else {
            cancelAutoClose()
            NSApp.activate(ignoringOtherApps: true)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func close() {
        cancelAutoClose()
        popover.performClose(nil)
    }

    // MARK: - Auto close

    private func scheduleAutoClose() {
        cancelAutoClose()
        guard openedAutomatically, model.session == nil, model.wipe == nil, !isHovering else { return }
        let seconds = TimeInterval(max(2, model.prefs.autoCloseSeconds))
        autoCloseTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.model.session == nil, self.model.wipe == nil, !self.isHovering else { return }
                self.close()
            }
        }
    }

    private func cancelAutoClose() {
        autoCloseTimer?.invalidate()
        autoCloseTimer = nil
    }

    private func userInteracted() {
        guard openedAutomatically else { return }
        // Typing or clicking: restart the countdown from zero.
        scheduleAutoClose()
    }

    private func hoverChanged(_ hovering: Bool) {
        isHovering = hovering
        guard openedAutomatically else { return }
        hovering ? cancelAutoClose() : scheduleAutoClose()
    }

    func popoverDidClose(_ notification: Notification) {
        cancelAutoClose()
        openedAutomatically = false
        isHovering = false
    }

    // MARK: - Right click menu

    private func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: L("Open Backer", "Open Backer"), action: #selector(openFromMenu), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("Instellingen…", "Settings…"), action: #selector(settingsFromMenu), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Stop Backer", "Quit Backer"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func openFromMenu() { show(automatically: false) }
    @objc private func settingsFromMenu() { openSettings() }
}
