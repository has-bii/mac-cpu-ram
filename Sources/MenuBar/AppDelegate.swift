import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let tabs = NSTabView()
    private let cpuValue = NSTextField(labelWithString: "—")
    private let ramValue = NSTextField(labelWithString: "—")
    private let quitMenu = NSMenu()
    private var clickMonitors: [Any] = []
    private var timer: Timer?
    private var detailsTimer: Timer?
    private let cpuDetails = CPUDetailsView()
    private let ramDetails = NSStackView()
    private let ramApps = NSStackView()
    private var ramBreakdownValues: [(label: NSTextField, bytes: KeyPath<RAMBreakdown, UInt64>)] = []
    private lazy var topAppsSampling = TopAppsSampling(collect: sampleTopApps) { [weak self] rankings in
        self?.renderTopApps(cpu: rankings.cpu, ram: rankings.ram)
    }
    private lazy var monitor = UsageMonitor(sampleCPU: sampleCPU, sampleRAM: sampleRAM) { [weak self] text in
        self?.item.button?.title = text
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let quit = quitMenu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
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
        tabs.frame = NSRect(origin: .zero, size: size)
        for (name, value) in [("CPU", cpuValue), ("RAM", ramValue)] {
            let tab = NSTabViewItem(identifier: name)
            tab.label = name
            let caption = NSTextField(labelWithString: "Overall \(name) Usage")
            caption.textColor = .secondaryLabelColor
            value.font = .monospacedDigitSystemFont(ofSize: 26, weight: .semibold)
            let stack = NSStackView(views: [caption, value])
            stack.orientation = .vertical
            stack.alignment = .centerX
            stack.translatesAutoresizingMaskIntoConstraints = false
            let content = NSView()
            content.addSubview(stack)
            stack.centerXAnchor.constraint(equalTo: content.centerXAnchor).isActive = true
            if name == "CPU" {
                stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20).isActive = true
                caption.font = .systemFont(ofSize: 12, weight: .medium)
                value.font = .monospacedDigitSystemFont(ofSize: 46, weight: .bold)
                stack.spacing = 2
                cpuDetails.translatesAutoresizingMaskIntoConstraints = false
                content.addSubview(cpuDetails)
                NSLayoutConstraint.activate([
                    cpuDetails.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 15),
                    cpuDetails.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
                    cpuDetails.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -8),
                ])
            } else {
                stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 8).isActive = true
                configureRAMDetails(in: content, below: stack)
            }
            tab.view = content
            tabs.addTabViewItem(tab)
        }
        let controller = NSViewController()
        controller.view = tabs
        popover.contentViewController = controller
        popover.contentSize = size
        popover.behavior = .applicationDefined
        popover.delegate = self
    }

    private func configureRAMDetails(in content: NSView, below summary: NSView) {
        ramDetails.orientation = .vertical
        ramDetails.alignment = .leading
        ramDetails.spacing = 2
        ramDetails.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(ramDetails)
        NSLayoutConstraint.activate([
            ramDetails.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: 6),
            ramDetails.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            ramDetails.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
        ])
        addRAMHeading("RAM Breakdown")
        let categories: [(String, KeyPath<RAMBreakdown, UInt64>)] = [
            ("App", \.app), ("Wired", \.wired), ("Compressed", \.compressed),
        ]
        ramBreakdownValues = categories.map { (addUsageRow($0.0, "—", to: ramDetails), $0.1) }
        if let lastRow = ramDetails.arrangedSubviews.last { ramDetails.setCustomSpacing(8, after: lastRow) }
        addRAMHeading("Top Apps · Memory Footprint")
        ramApps.orientation = .vertical
        ramApps.alignment = .leading
        ramApps.spacing = 2
        ramDetails.addArrangedSubview(ramApps)
        ramApps.widthAnchor.constraint(equalTo: ramDetails.widthAnchor).isActive = true
    }

    private func addRAMHeading(_ title: String) {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        ramDetails.addArrangedSubview(label)
    }

    @discardableResult
    private func addUsageRow(_ name: String, _ value: String, to stack: NSStackView) -> NSTextField {
        let label = NSTextField(labelWithString: name)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let amount = NSTextField(labelWithString: value)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        amount.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        amount.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [label, amount])
        row.distribution = .fill
        row.alignment = .firstBaseline
        stack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return amount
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

    private func renderTopApps(cpu: [AppCPUUsage]?, ram: [AppFootprint]?) {
        cpuDetails.renderApps(cpu)
        renderAppRows(ram?.map { ($0.name, Self.formatBytes($0.bytes)) },
                      in: ramApps, emptyMessage: "No app footprints available")
    }

    private func renderAppRows(_ rows: [(name: String, value: String)]?, in stack: NSStackView,
                               emptyMessage: String) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let rows, !rows.isEmpty {
            for row in rows {
                addUsageRow(row.name, row.value, to: stack)
            }
        } else {
            let label = NSTextField(labelWithString: rows == nil ? "Sampling…" : emptyMessage)
            stack.addArrangedSubview(label)
        }
    }

    private static func formatBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
    }

    private func stopDetailsSampling() {
        detailsTimer?.invalidate()
        detailsTimer = nil
        topAppsSampling.stop()
    }

    private func restartDetailsTimer() {
        detailsTimer?.invalidate()
        topAppsSampling.start()
        renderTopApps(cpu: nil, ram: nil)
        refreshTopApps()
        let timer = Timer(timeInterval: 5, target: self, selector: #selector(refreshDetails(_:)), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        detailsTimer = timer
    }

    @objc private func refreshDetails(_ timer: Timer) {
        guard detailsTimer === timer, popover.isShown else { return }
        refreshTopApps()
    }

    @objc private func readoutClicked(_ button: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            popover.close()
            quitMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY), in: button)
        } else if popover.isShown {
            popover.close()
        } else {
            tabs.selectTabViewItem(withIdentifier: "CPU")
            updatePopoverValues()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            if popover.isShown {
                // AppKit can retain the keyboard focus ring on the previously selected tab.
                tabs.window?.makeFirstResponder(nil)
                watchOutsideClicks(relativeTo: button)
            }
        }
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
        cpuValue.stringValue = monitor.cpuText
        cpuValue.textColor = monitor.cpuBreakdown == nil ? .secondaryLabelColor : .labelColor
        cpuDetails.renderBreakdown(monitor.cpuBreakdown)
        ramValue.stringValue = monitor.ramText
        for (label, bytes) in ramBreakdownValues {
            label.stringValue = monitor.ramBreakdown.map { Self.formatBytes($0[keyPath: bytes]) } ?? "—"
        }
    }

    private func refreshUsage() {
        monitor.refresh()
        if popover.isShown { updatePopoverValues() }
    }

    private func restartTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 5, target: self, selector: #selector(refresh(_:)), userInfo: nil, repeats: true)
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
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
