import AppKit
import Combine
import SwiftUI
import UserNotifications

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, UNUserNotificationCenterDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let minimalPopover = NSPopover()
    private let notifications = UNUserNotificationCenter.current()
    private let panel = PanelNavigation()
    private let timerImage = StopwatchIcon.image()
    private let pauseImage = StopwatchIcon.image(paused: true)
    private let animationInterval = 1.0 / 12
    private lazy var model = TimerModel { [weak self] in self?.notifyCompletion() }
    private lazy var settingsWindow = makeSettingsWindow()
    private var statusUpdates: AnyCancellable?
    private var ticker: Timer?
    private var pointerMonitor: Timer?
    private var pointerOutsideSince: TimeInterval?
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
        minimalPopover.behavior = .transient
        minimalPopover.animates = false
        minimalPopover.delegate = self

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "X Timer"
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        }

        statusUpdates = model.$phase.combineLatest(model.$remainingSeconds, model.$menuBarDisplay)
            .sink { [weak self] phase, seconds, display in
                self?.updateStatus(phase: phase, seconds: seconds, display: display)
                self?.updateTicker(phase: phase, display: display)
            }

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(displayOptionsDidChange),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.delegate = self
        popover.appearance = NSAppearance(named: .darkAqua)
        if #available(macOS 14.0, *) {
            popover.hasFullSizeContent = true
        }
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
        pointerMonitor?.invalidate()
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
            pointerOutsideSince = nil
            menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: bottom), in: button)
        } else if model.panelMode == .minimal {
            toggleMinimalPopover(relativeTo: button)
        } else {
            togglePopover(relativeTo: button)
        }
    }

    private func toggleMinimalPopover(relativeTo button: NSStatusBarButton) {
        if minimalPopover.isShown {
            minimalPopover.close()
            return
        }

        model.refresh()
        let hostingController = NSHostingController(rootView: MinimalTimerPanel(
            model: model,
            onStart: { [weak self] in self?.requestNotificationsIfNeeded() },
            onClose: { [weak self] in self?.minimalPopover.close() }
        ))
        hostingController.sizingOptions = [.preferredContentSize]
        minimalPopover.contentViewController = hostingController
        activateApplication()
        minimalPopover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if let window = hostingController.view.window {
            window.makeKey()
            window.makeFirstResponder(nil)
        }
    }

    private func togglePopover(relativeTo button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            model.refresh()
            activateApplication()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    @objc private func openSettings() {
        popover.performClose(nil)
        minimalPopover.close()
        activateApplication()
        settingsWindow.makeKeyAndOrderFront(nil)
    }

    private func activateApplication() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func makeSettingsWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: TimerSettings(model: model)))
        window.title = "X Timer 设置"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    func popoverWillShow(_ notification: Notification) {
        pointerOutsideSince = nil
        pointerMonitor?.invalidate()
        let monitor = Timer(
            timeInterval: 0.05, target: self, selector: #selector(checkPointer(_:)),
            userInfo: notification.object, repeats: true
        )
        RunLoop.main.add(monitor, forMode: .default)
        pointerMonitor = monitor
    }

    func popoverWillClose(_ notification: Notification) {
        pointerMonitor?.invalidate()
        pointerMonitor = nil
    }

    func popoverDidClose(_ notification: Notification) {
        if notification.object as? NSPopover === popover {
            panel.showsPresets = false
        }
    }

    @objc private func checkPointer(_ monitor: Timer) {
        guard let shownPopover = monitor.userInfo as? NSPopover,
              let window = shownPopover.contentViewController?.view.window else { return }
        if window.frame.contains(NSEvent.mouseLocation) {
            pointerOutsideSince = nil
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        guard let since = pointerOutsideSince else {
            pointerOutsideSince = now
            return
        }
        guard now - since >= 1 else { return }

        if shownPopover === minimalPopover {
            shownPopover.close()
        } else {
            shownPopover.performClose(nil)
        }
    }

    @objc private func didWake(_ notification: Notification) {
        model.refresh()
    }

    @objc private func displayOptionsDidChange() {
        updateStatus(phase: model.phase, seconds: model.remainingSeconds, display: model.menuBarDisplay)
        updateTicker(phase: model.phase, display: model.menuBarDisplay)
    }

    private func updateStatus(phase: TimerModel.Phase, seconds: Int, display: TimerModel.MenuBarDisplay) {
        guard let button = statusItem.button else { return }
        let showsTime = display == .countdown && (phase == .running || phase == .paused)
        if display == .rotatingHand, (phase == .running || phase == .paused),
           !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            button.image = StopwatchIcon.image(elapsed: model.elapsedTime())
        } else {
            button.image = showsTime && phase == .paused ? pauseImage : timerImage
        }
        button.imagePosition = showsTime ? .imageLeading : .imageOnly
        button.title = showsTime ? TimerModel.clockText(for: seconds) : ""
        button.setAccessibilityLabel(showsTime ? "X Timer，剩余 \(seconds / 60) 分 \(seconds % 60) 秒" : "X Timer")
    }

    private func updateTicker(phase: TimerModel.Phase, display: TimerModel.MenuBarDisplay) {
        guard phase == .running else {
            ticker?.invalidate()
            ticker = nil
            return
        }
        let rotates = display == .rotatingHand && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let interval = rotates ? animationInterval : 0.25
        guard ticker?.timeInterval != interval else { return }
        ticker?.invalidate()
        let ticker = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(rotateHand: rotates) }
        }
        ticker.tolerance = rotates ? 0.01 : 0.05
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker
    }

    private func tick(rotateHand: Bool) {
        let now = Date.now
        model.refresh(at: now)
        if rotateHand, model.phase == .running {
            statusItem.button?.image = StopwatchIcon.image(elapsed: model.elapsedTime(at: now))
        }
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
        content.sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: "Completion.aiff"))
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

private enum StopwatchIcon {
    private static let secondsPerRevolution: TimeInterval = 10

    static func image(elapsed: TimeInterval = 0, paused: Bool = false) -> NSImage {
        let angle = elapsed * 2 * .pi / secondsPerRevolution
        let image = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { _ in
            NSColor.black.setStroke()

            let dial = NSBezierPath(ovalIn: NSRect(x: 3.25, y: 1.75, width: 13.5, height: 13.5))
            dial.lineWidth = 1.5
            dial.stroke()

            let details = NSBezierPath()
            details.lineWidth = 1.5
            details.lineCapStyle = .round
            details.move(to: NSPoint(x: 8.25, y: 17.75))
            details.line(to: NSPoint(x: 11.75, y: 17.75))
            details.move(to: NSPoint(x: 10, y: 15.25))
            details.line(to: NSPoint(x: 10, y: 17.75))
            details.move(to: NSPoint(x: 15.25, y: 14.25))
            details.line(to: NSPoint(x: 16.5, y: 15.5))
            if paused {
                for x in [8.5, 11.5] {
                    details.move(to: NSPoint(x: x, y: 6.75))
                    details.line(to: NSPoint(x: x, y: 10.25))
                }
            } else {
                details.move(to: NSPoint(x: 10, y: 8.5))
                details.line(to: NSPoint(x: 10 + 4 * sin(angle), y: 8.5 + 4 * cos(angle)))
            }
            details.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}
