import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var status: StatusController?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let status = StatusController(model: model)
        status.openSettings = { [weak self] in self?.showSettings() }
        self.status = status
        model.notifier.onOpen = { [weak status] in status?.show(automatically: false) }
        model.onShowOnboarding = { [weak self] in self?.showOnboarding() }

        // First launch: start at login.
        if !model.prefs.didFirstLaunch {
            model.prefs.didFirstLaunch = true
            #if !DEBUG
            LoginItem.set(true)
            #endif
        }
        if !model.prefs.onboardingDone { model.isOnboarding = true }

        model.start()

        if !model.prefs.onboardingDone {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.showOnboarding() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        status?.show(automatically: false)
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // A running copy is paused cleanly so it can be resumed next time.
        model.stop()
        return .terminateNow
    }

    private func showOnboarding() {
        model.isOnboarding = true
        settingsWindow?.close()
        status?.close()
        if onboardingWindow == nil {
            let view = OnboardingView(model: model) { [weak self] in self?.finishOnboarding() }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Backer"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            onboardingWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    private func finishOnboarding() {
        model.finishOnboarding()
        onboardingWindow?.orderOut(nil)
        onboardingWindow = nil
        // Show where Backer lives now.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.status?.show(automatically: false) }
    }

    private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "Backer"
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

extension AppDelegate: NSWindowDelegate {
    /// Closing the onboarding with the red button counts as "later": it comes back next launch.
    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === onboardingWindow else { return }
        model.isOnboarding = false
        onboardingWindow = nil
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
