import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let tabs = NSTabView()
    private let tabSelector = UsageTabSelector(frame: .zero)

    private let readoutMenu = NSMenu()
    private var launchAtLoginItem: NSMenuItem?
    private var clickMonitors: [Any] = []
    private var appearanceObservation: NSKeyValueObservation?
    private let samplingInterval: TimeInterval = 1
    private let samplingTolerance: TimeInterval = 0.1
    private var timer: Timer?
    private var detailsTimer: Timer?
    private let cpuDetails = CPUDetailsView()
    private let ramDetails = RAMDetailsView()
    private var latestRankings: TopAppsSampling.Rankings?
    private lazy var topAppsSampling = TopAppsSampling(collect: sampleTopApps) { [weak self] rankings in
        self?.latestRankings = rankings
        self?.renderTopApps()
    }
    private lazy var monitor = UsageMonitor(sampleCPU: sampleCPU, sampleRAM: sampleRAM) { [weak self] text in
        self?.item.button?.title = text
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if #available(macOS 13, *) {
            let toggle = readoutMenu.addItem(withTitle: "Launch at Login", action: #selector(toggleLaunchAtLogin(_:)), keyEquivalent: "")
            toggle.target = self
            launchAtLoginItem = toggle
        }
        let quit = readoutMenu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        if let button = item.button {
            button.target = self
            button.action = #selector(readoutClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        configurePopover()
        let workspaceNotifications = NSWorkspace.shared.notificationCenter
        workspaceNotifications.addObserver(
            self, selector: #selector(willSleep(_:)), name: NSWorkspace.willSleepNotification, object: nil
        )
        workspaceNotifications.addObserver(
            self, selector: #selector(didWake(_:)), name: NSWorkspace.didWakeNotification, object: nil
        )
        refreshUsage()
        restartTimer()
    }

    private func configurePopover() {
        let size = NSSize(width: 300, height: 438)
        let surface = UsagePopoverSurface(frame: NSRect(origin: .zero, size: size))
        tabs.tabViewType = .noTabsNoBorder
        tabs.drawsBackground = false
        tabs.translatesAutoresizingMaskIntoConstraints = false

        tabSelector.segmentCount = 2
        tabSelector.trackingMode = .selectOne
        tabSelector.target = self
        tabSelector.action = #selector(tabChanged(_:))
        tabSelector.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(tabSelector)
        surface.addSubview(tabs)
        NSLayoutConstraint.activate([
            tabSelector.topAnchor.constraint(equalTo: surface.topAnchor, constant: 14),
            tabSelector.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
            tabSelector.widthAnchor.constraint(equalToConstant: 124),
            tabSelector.heightAnchor.constraint(equalToConstant: 28),
            tabs.topAnchor.constraint(equalTo: tabSelector.bottomAnchor, constant: 2),
            tabs.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            tabs.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            tabs.bottomAnchor.constraint(equalTo: surface.bottomAnchor),
        ])
        let details: [(String, NSView)] = [("CPU", cpuDetails), ("RAM", ramDetails)]
        for (index, (name, view)) in details.enumerated() {
            tabSelector.setLabel(name, forSegment: index)
            tabSelector.setWidth(60, forSegment: index)
            let tab = NSTabViewItem(identifier: name)
            tab.label = name
            tab.view = view
            tabs.addTabViewItem(tab)
        }
        let controller = NSViewController()
        controller.view = surface
        popover.contentViewController = controller
        popover.contentSize = size
        popover.behavior = .applicationDefined
        popover.delegate = self
        // The status item can have a different appearance from the app.
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.initial, .new]) { [weak self] app, _ in
            MainActor.assumeIsolated { self?.popover.appearance = app.effectiveAppearance }
        }
    }

    @objc private func tabChanged(_ sender: NSSegmentedControl) {
        tabs.selectTabViewItem(at: sender.selectedSegment)
        sender.needsDisplay = true
        if popover.isShown { renderTopApps() }
    }


    private func refreshTopApps() {
        topAppsSampling.refresh {
            NSWorkspace.shared.runningApplications.compactMap { app -> RunningApp? in
                guard let url = app.bundleURL, url.pathExtension.lowercased() == "app", let name = app.localizedName else { return nil }
                return RunningApp(pid: app.processIdentifier, name: name, bundlePath: url.path,
                                  executablePath: app.executableURL?.path, isRegular: app.activationPolicy == .regular)
            }
        }
    }

    private func renderTopApps() {
        if tabs.selectedTabViewItem?.view === ramDetails {
            ramDetails.renderApps(latestRankings?.ram)
        } else {
            cpuDetails.renderApps(latestRankings?.cpu)
        }
    }

    private func stopDetailsSampling() {
        detailsTimer?.invalidate()
        detailsTimer = nil
        topAppsSampling.stop()
    }

    private func restartDetailsTimer() {
        detailsTimer?.invalidate()
        topAppsSampling.start()
        latestRankings = nil
        renderTopApps()
        refreshTopApps()
        detailsTimer = makeSamplingTimer(selector: #selector(refreshDetails(_:)))
    }

    @objc private func refreshDetails(_ timer: Timer) {
        guard detailsTimer === timer, popover.isShown else { return }
        refreshTopApps()
    }

    @objc private func readoutClicked(_ button: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            popover.close()
            if #available(macOS 13, *) {
                launchAtLoginItem?.state = SMAppService.mainApp.status == .enabled ? .on : .off
            }
            readoutMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY), in: button)
        } else if popover.isShown {
            popover.close()
        } else {
            tabSelector.selectedSegment = 0
            tabChanged(tabSelector)
            updatePopoverValues()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            if popover.isShown {
                watchOutsideClicks(relativeTo: button)
            }
        }
    }

    @available(macOS 13, *)
    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        let service = SMAppService.mainApp
        let status = service.status
        let enabling = status != .enabled
        var failure: String?
        do {
            if !enabling {
                try service.unregister()
            } else if status != .requiresApproval {
                try service.register()
            }
        } catch {
            failure = error.localizedDescription
        }

        let updatedStatus = service.status
        sender.state = updatedStatus == .enabled ? .on : .off
        let needsApproval = enabling && updatedStatus == .requiresApproval
        guard needsApproval || failure != nil || (updatedStatus == .enabled) != enabling else { return }

        NSApp.activate(ignoringOtherApps: true)
        guard needsApproval else {
            showLaunchAtLoginFailure(failure)
            return
        }

        let alert = NSAlert()
        alert.messageText = "Launch at Login Needs Approval"
        alert.informativeText = "Allow Usage Monitor in System Settings to launch it when you sign in."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Not Now")
        alert.addButton(withTitle: "Turn Off Launch at Login")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            SMAppService.openSystemSettingsLoginItems()
        case .alertThirdButtonReturn:
            do {
                try service.unregister()
            } catch {
                showLaunchAtLoginFailure(error.localizedDescription)
            }
        default:
            break
        }
    }

    private func showLaunchAtLoginFailure(_ detail: String?) {
        let alert = NSAlert()
        alert.messageText = "Could Not Change Launch at Login"
        alert.informativeText = detail ?? "macOS did not apply the requested change."
        alert.runModal()
    }

    private func watchOutsideClicks(relativeTo button: NSStatusBarButton) {
        // Keep readout clicks out of outside dismissal so one click cannot close and reopen the popover.
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self, weak button] event in
            guard let self, event.window !== tabs.window else { return event }
            if let button, event.window === button.window,
               button.bounds.contains(button.convert(event.locationInWindow, from: nil)) {
                return event
            }
            popover.close()
            return event
        }) {
            clickMonitors.append(local)
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.popover.close() }
        }) {
            clickMonitors.append(global)
        }
    }


    func popoverWillShow(_ notification: Notification) {
        restartDetailsTimer()
    }

    func popoverWillClose(_ notification: Notification) {
        stopDetailsSampling()
        clickMonitors.forEach(NSEvent.removeMonitor)
        clickMonitors.removeAll()
    }

    private func updatePopoverValues() {
        cpuDetails.renderUsage(monitor.cpuBreakdown, text: monitor.cpuText)
        ramDetails.renderUsage(monitor.ramBreakdown, text: monitor.ramText)
    }

    private func refreshUsage() {
        monitor.refresh()
        if popover.isShown { updatePopoverValues() }
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = makeSamplingTimer(selector: #selector(refresh(_:)))
    }

    private func makeSamplingTimer(selector: Selector) -> Timer {
        let timer = Timer(timeInterval: samplingInterval, target: self, selector: selector, userInfo: nil, repeats: true)
        timer.tolerance = samplingTolerance
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    func applicationWillTerminate(_ notification: Notification) {
        popover.close()
        timer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func willSleep(_ notification: Notification) {
        // Disarm the timer before sleep so an overdue tick cannot beat the wake notification.
        timer?.invalidate()
        stopDetailsSampling()
    }

    @objc private func didWake(_ notification: Notification) {
        monitor.refreshAfterWake()
        if popover.isShown {
            updatePopoverValues()
            restartDetailsTimer()
        }
        restartTimer()
    }

    @objc private func refresh(_ timer: Timer) {
        refreshUsage()
    }
}
