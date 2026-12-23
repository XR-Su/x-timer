import AppKit
import Combine
import SwiftUI
import UserNotifications

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, UNUserNotificationCenterDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let notifications = UNUserNotificationCenter.current()
    private let panel = PanelNavigation()
    private let timerImage = NSImage(systemSymbolName: "timer", accessibilityDescription: nil)
    private let pauseImage = NSImage(systemSymbolName: "pause.circle", accessibilityDescription: nil)
    private lazy var model = TimerModel { [weak self] in self?.notifyCompletion() }
    private lazy var settingsWindow = makeSettingsWindow()
    private var statusUpdates: AnyCancellable?
    private var ticker: Timer?
    private var requestedNotifications = false

    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        notifications.delegate = self
        installEditMenu()
        configurePopover()

        timerImage?.isTemplate = true
        pauseImage?.isTemplate = true
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "X Timer"
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        }

        statusUpdates = model.$phase.combineLatest(model.$remainingSeconds, model.$showsMenuBarCountdown)
            .sink { [weak self] phase, seconds, showsMenuBarCountdown in
                self?.updateStatus(phase: phase, seconds: seconds, showsMenuBarCountdown: showsMenuBarCountdown)
                self?.updateTicker(phase: phase)
            }

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil
        )
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.delegate = self
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.hasFullSizeContent = true
        let hostingController = NSHostingController(rootView: TimerPanel(
            model: model,
            navigation: panel,
            onStart: { [weak self] in self?.requestNotificationsIfNeeded() }
        ))
        let contentSize = NSSize(width: TimerPanel.width, height: TimerPanel.height)
        let container = NSViewController()
        let contentView = NSView(frame: NSRect(origin: .zero, size: contentSize))
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = TimerPanel.backgroundColor.cgColor
        container.view = contentView
        container.addChild(hostingController)

        let panelView = hostingController.view
        panelView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(panelView)
        let safeArea = contentView.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            panelView.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            panelView.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            panelView.topAnchor.constraint(equalTo: safeArea.topAnchor),
            panelView.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor)
        ])
        popover.contentViewController = container
        popover.contentSize = contentSize
    }

    func applicationWillTerminate(_ notification: Notification) {
        ticker?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func statusItemClicked(_ button: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || (event.type == .leftMouseUp && event.modifierFlags.contains(.control)) {
            let menu = NSMenu()
            let settingsItem = menu.addItem(
                withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ""
            )
            settingsItem.target = self
            menu.addItem(.separator())
            let quitItem = menu.addItem(
                withTitle: "退出 X Timer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""
            )
            quitItem.target = NSApp
            let bottom = button.isFlipped ? button.bounds.maxY : button.bounds.minY
            menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: bottom), in: button)
        } else {
            togglePopover(relativeTo: button)
        }
    }

    private func togglePopover(relativeTo button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            model.refresh()
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    @objc private func openSettings() {
        popover.performClose(nil)
        NSApp.activate()
        settingsWindow.makeKeyAndOrderFront(nil)
    }

    private func makeSettingsWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: TimerSettings(model: model)))
        window.title = "X Timer 设置"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    func popoverDidClose(_ notification: Notification) {
        panel.showsPresets = false
    }

    @objc private func didWake(_ notification: Notification) {
        model.refresh()
    }

    private func updateStatus(phase: TimerModel.Phase, seconds: Int, showsMenuBarCountdown: Bool) {
        guard let button = statusItem.button else { return }
        button.image = phase == .paused ? pauseImage : timerImage
        let showsTime = showsMenuBarCountdown && (phase == .running || phase == .paused)
        button.imagePosition = showsTime ? .imageLeading : .imageOnly
        button.title = showsTime ? TimerModel.clockText(for: seconds) : ""
        button.setAccessibilityLabel(showsTime ? "X Timer，剩余 \(seconds / 60) 分 \(seconds % 60) 秒" : "X Timer")
    }

    private func updateTicker(phase: TimerModel.Phase) {
        guard phase == .running else {
            ticker?.invalidate()
            ticker = nil
            return
        }
        guard ticker == nil else { return }
        let ticker = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.refresh() }
        }
        ticker.tolerance = 0.05
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker
    }

    private func requestNotificationsIfNeeded() {
        guard !requestedNotifications else { return }
        requestedNotifications = true
        notifications.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notifyCompletion() {
        let content = UNMutableNotificationContent()
        content.title = "倒计时结束"
        content.body = "\(model.selectedMinutes) 分钟到了。"
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        notifications.add(request) { error in
            if let error {
                NSLog("X Timer notification: %@", error.localizedDescription)
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    private func installEditMenu() {
        let menuBar = NSMenu()
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menuBar.addItem(editMenuItem)
        menuBar.setSubmenu(editMenu, for: editMenuItem)
        NSApp.mainMenu = menuBar
    }
}
