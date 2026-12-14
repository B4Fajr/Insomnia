import AppKit
import SwiftUI

@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    static let autosaveName = "insomnia.status"

    let manager: SessionManager
    let status: any StatusSource
    let model = MenuBarModel()

    private let reminder = ReminderScheduler()
    private let statusItem: NSStatusItem
    private let showSettings: () -> Void
    private let editor = TimerDurationViewController()
    private let popover = NSPopover()
    private var host: StatusHostingView?
    private var widthWriter: StatusWidthWriter?
    private var holdTimer: Timer?
    private var startupTick: Timer?
    private var operationGeneration = 0
    private var networkPickerBusy = false

    init(manager: SessionManager, status: any StatusSource, showSettings: @escaping () -> Void) {
        self.manager = manager
        self.status = status
        self.showSettings = showSettings
        Self.seedPreferredPositionIfNeeded()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = Self.autosaveName
        statusItem.behavior = [.terminationOnRemoval]
        super.init()

        popover.contentViewController = editor
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        editor.onSet = { [weak self] duration in
            guard let self else { return }
            self.run(duration: duration, retryText: self.editor.text)
        }
        editor.onCancel = { [weak self] in self?.popover.close() }
        installButton()
        sessionChanged()
        observeSession()
    }

    private static func seedPreferredPositionIfNeeded() {
        let defaults = UserDefaults.standard
        let key = "NSStatusItem Preferred Position \(autosaveName)"
        if defaults.object(forKey: key) == nil { defaults.set(40, forKey: key) }
    }

    private func installButton() {
        guard let button = statusItem.button else { return }
        widthWriter = StatusWidthWriter { [statusItem] in statusItem.length = $0 }
        let view = StatusHostingView(rootView: StatusRootView(
            model: model, manager: manager, onWidthChange: { [weak self] in self?.setWidth($0) }
        ))
        view.sizingOptions = [.intrinsicContentSize]
        view.autoresizingMask = [.height]
        view.frame = NSRect(origin: .zero, size: NSSize(width: 0, height: button.bounds.height))
        button.addSubview(view)
        host = view
        setWidth(view.fittingSize.width)

        // Both icon and countdown share AppKit's native action. The hosting
        // view never tries to recognize reconstructed down/up gestures.
        button.target = self
        button.action = #selector(buttonPressed(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        (button.cell as? NSButtonCell)?.highlightsBy = []
        button.setAccessibilityLabel("Insomnia")
    }

    private func setWidth(_ width: CGFloat) {
        let rounded = max(24, width.rounded(.up))
        if let host, host.frame.width != rounded { host.frame.size.width = rounded }
        widthWriter?.write(rounded)
    }

    private func observeSession() {
        withObservationTracking {
            _ = manager.session
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.sessionChanged()
                self?.observeSession()
            }
        }
    }

    private func sessionChanged() {
        reminder.sync(endsAt: manager.session?.endsAt)
        if !manager.isActive { stopHold() }
        if popover.isShown {
            editor.setLimits(defaultDuration: defaultDuration, maximum: manager.config.maxDuration)
        }
        let active = manager.isActive
        let add = NSAccessibilityCustomAction(name: active ? "Add one hour" : "Start a one-hour timer") { [weak self] in
            self?.run(duration: 3600)
            return self != nil
        }
        let end = NSAccessibilityCustomAction(name: "End session") { [weak self] in
            self?.endSession()
            return self != nil
        }
        statusItem.button?.setAccessibilityCustomActions(active ? [add, end] : [add])
        statusItem.button?.toolTip = active ? "+ adds one hour. Hold × to end." : "+ starts a one-hour timer."
    }

    @objc private func buttonPressed(_ button: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            showMenu()
            return
        }
        guard event?.type == .leftMouseDown else {
            toggleEditor()
            return
        }
        switch actionUnderPointer(in: button, event: event) {
        case .editor: toggleEditor()
        case .addHour: run(duration: 3600)
        case .holdToEnd: beginHold()
        case nil: break
        }
    }

    /// On macOS 27 the status-item relay places mouse events at the middle
    /// of the window. Read the live pointer once to select the control.
    private func actionUnderPointer(in button: NSStatusBarButton, event: NSEvent?) -> StatusQuickAction? {
        guard let window = button.window else { return nil }
        let windowPoint: NSPoint
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27, let event, event.window === window {
            windowPoint = event.locationInWindow
        } else {
            windowPoint = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        }
        return action(at: windowPoint, in: button)
    }

    private func action(at windowPoint: NSPoint, in button: NSStatusBarButton) -> StatusQuickAction? {
        let point = button.convert(windowPoint, from: nil)
        guard button.bounds.contains(point) else { return nil }
        return StatusQuickAction.at(x: point.x, width: button.bounds.width, sessionActive: manager.isActive)
    }

    private var defaultDuration: TimeInterval? {
        guard !manager.isActive else { return nil }
        let preset = manager.config.defaultPreset
        guard preset.isFinite, preset > 0 else { return nil }
        return SessionMath.clamp(preset, maxDuration: manager.config.maxDuration)
    }

    private func toggleEditor() {
        guard !model.starting else { return }
        stopHold()
        model.iconBounce += 1
        if editor.isViewLoaded, editor.view.window?.isVisible == true {
            popover.close()
        } else {
            showEditor()
        }
    }

    private func showEditor(text: String = "", error: String? = nil) {
        guard let button = statusItem.button else { return }
        editor.prepare(text: text, defaultDuration: defaultDuration, maximum: manager.config.maxDuration, error: error)
        popover.contentSize = editor.view.fittingSize
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func popoverDidShow(_ notification: Notification) {
        editor.focus()
    }

    private func run(duration: TimeInterval, retryText: String? = nil) {
        guard !model.starting else { return }
        stopHold()
        popover.close()
        operationGeneration += 1
        let generation = operationGeneration
        let session = manager.session
        let now = Date()
        let maxDuration = manager.config.maxDuration
        let projected = session.map { SessionMath.extended($0, by: duration, now: now, maxDuration: maxDuration) }
            ?? SessionMath.newSession(now: now, duration: duration, maxDuration: maxDuration)
        model.starting = session == nil
        showProjection(projected, at: now)
        if model.starting { tickProjection(projected) }

        Task { @MainActor in
            if session == nil { await manager.start(duration: duration) }
            else { await manager.extend(by: duration) }
            guard operationGeneration == generation else { return }
            startupTick?.invalidate()
            startupTick = nil
            model.pendingCountdown = nil
            model.starting = false
            if session == nil, !manager.isActive, let error = manager.lastError {
                let value = retryText ?? TimerDurationEntry.label(duration)
                showEditor(text: value, error: error)
            }
        }
    }

    private func showProjection(_ session: Session, at now: Date) {
        let text = SessionMath.formatCountdown(remaining: session.remaining(at: now), shape: session.countdownShape)
        if model.pendingCountdown != text { model.pendingCountdown = text }
    }

    private func tickProjection(_ session: Session) {
        let timer = Timer(fire: SessionMath.nextSecondBoundary(after: Date()), interval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.showProjection(session, at: Date()) }
        }
        timer.tolerance = 0.1
        startupTick = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func beginHold() {
        guard manager.isActive, holdTimer == nil, model.endProgress < 1, NSEvent.pressedMouseButtons & 1 != 0 else { return }
        popover.close()
        let started = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateHold(started: started) }
        }
        holdTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func updateHold(started: TimeInterval) {
        guard let session = manager.session, NSEvent.pressedMouseButtons & 1 != 0,
              let button = statusItem.button, let window = button.window,
              action(at: window.convertPoint(fromScreen: NSEvent.mouseLocation), in: button) == .holdToEnd else {
            stopHold()
            return
        }
        let progress = StatusQuickAction.progress(elapsed: ProcessInfo.processInfo.systemUptime - started)
        model.endProgress = progress
        if progress == 1 {
            holdTimer?.invalidate()
            holdTimer = nil
            // Let the completed ring draw before the countdown disappears.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                guard let self, manager.session?.startedAt == session.startedAt else { return }
                endSession()
            }
        }
    }

    private func stopHold() {
        holdTimer?.invalidate()
        holdTimer = nil
        model.endProgress = 0
    }

    private func showMenu() {
        guard let button = statusItem.button else { return }
        stopHold()
        popover.close()
        status.refreshInstant()
        status.refreshOnDemand()
        let menu = StatusMenu.menu(
            menuItems(),
            target: self,
            toggleCharging: #selector(menuToggleCharging),
            settings: #selector(menuOpenSettings),
            quit: #selector(menuQuit)
        )
        let network = NSMenuItem(title: "Switch Network…", action: #selector(menuSwitchNetwork), keyEquivalent: "")
        network.target = self
        network.isEnabled = !networkPickerBusy
        menu.insertItem(network, at: max(0, menu.items.count - 2))
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    private struct LocalNetworkResult: Decodable, Sendable { let code: String }
    private nonisolated static func runLocalToggle() async throws -> LocalNetworkResult {
        try await Task.detached(priority: .userInitiated) {
            let script = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/Insomnia Widget/relay/network-menu/local-toggle.mjs")
            let proc = Process()
            let pipe = Pipe()
            proc.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/node")
            proc.arguments = [script.path, "--toggle"]
            proc.standardOutput = pipe
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { throw URLError(.cannotParseResponse) }
            return try JSONDecoder().decode(LocalNetworkResult.self, from: data)
        }.value
    }

    private func pickerAlert(_ title: String, _ details: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = details
        NSApp.activate(ignoringOtherApps: true)
        return alert
    }

    @objc private func menuSwitchNetwork() {
        guard !networkPickerBusy else { return }
        networkPickerBusy = true
        Task { @MainActor in
            defer { networkPickerBusy = false }
            do {
                let result = try await Self.runLocalToggle()
                if result.code == "connected" { return }
                let detail: String
                switch result.code {
                case "no-known-network": detail = "No saved Wi-Fi network is in range."
                case "hotspot-not-visible": detail = "Your iPhone hotspot isn’t available right now."
                case "wifi-menu-unavailable": detail = "The Mac’s Wi-Fi menu couldn’t be opened. Check that Wi-Fi is visible in the menu bar."
                case "switch-unconfirmed": detail = "macOS tried to switch, but the new connection couldn’t be confirmed."
                case "permission": detail = "Insomnia Network Switch needs macOS permission."
                case "choice-changed": detail = "The available networks changed. Try Switch Network again."
                default: detail = "The local switch didn’t complete (" + result.code + "). Try again."
                }
                let alert = pickerAlert("Couldn’t switch networks", detail)
                alert.addButton(withTitle: "OK")
                alert.runModal()
            } catch {
                let alert = pickerAlert("Couldn’t switch networks", "Open Switch Network again to refresh the available connections.")
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
        }
    }

    private func menuItems() -> [StatusMenu.Item] {
        StatusMenu.items(
            sessionActive: manager.isActive,
            sleepHeld: manager.state.sleepDisabledByUs,
            machine: StatusLines.machine(
                lidClosed: status.lidClosed,
                watts: status.instantWatts(),
                wifiSSID: WiFiStatusName.display(
                    ssid: status.wifiSSID,
                    locationAuthorized: (status as? LiveStatusSource)?.locationPermission.isAuthorized ?? true
                ),
                batteryPercent: status.batteryPercent,
                isCharging: status.isCharging
            ),
            actions: StatusLines.actions(
                frozenCount: status.frozenCount,
                dockerPaused: status.dockerPaused,
                lastGap: status.lastGap
            ),
            error: manager.lastError,
            chargingAutomationEnabled: manager.config.startOnACPower
        )
    }

    @objc private func menuToggleCharging() {
        manager.updateConfig { $0.startOnACPower.toggle() }
    }

    @objc private func menuQuit() {
        NSApplication.shared.terminate(nil)
    }

    private func endSession() {
        guard manager.isActive else { return }
        stopHold()
        Task { @MainActor in await manager.end(reason: .user) }
    }

    @objc private func menuOpenSettings() {
        popover.close()
        showSettings()
    }
}

final class StatusHostingView: NSHostingView<StatusRootView> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
