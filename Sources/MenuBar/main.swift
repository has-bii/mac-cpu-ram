import AppKit
import Darwin

func sampleRAM() -> RAMBreakdown? {
    let installedBytes = ProcessInfo.processInfo.physicalMemory
    guard installedBytes > 0 else { return nil }

    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }

    var pageSize: vm_size_t = 0
    guard host_page_size(host, &pageSize) == KERN_SUCCESS, pageSize > 0 else { return nil }

    var stats = vm_statistics64_data_t()
    let expectedCount = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.stride)
    var count = expectedCount
    let result = withUnsafeMutablePointer(to: &stats) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(expectedCount)) {
            host_statistics64(host, HOST_VM_INFO64, $0, &count)
        }
    }
    guard result == KERN_SUCCESS, count == expectedCount else { return nil }

    // Internal pages exclude file-backed cache. Count physical compressor pages, not their uncompressed contents.
    let appPages = max(0, Int64(stats.internal_page_count) - Int64(stats.purgeable_count))
    return RAMBreakdown(
        app: UInt64(appPages) * UInt64(pageSize),
        wired: UInt64(stats.wire_count) * UInt64(pageSize),
        compressed: UInt64(stats.compressor_page_count) * UInt64(pageSize),
        installed: installedBytes
    )
}

private func readProcessUsage(_ pid: pid_t) -> rusage_info_v2? {
    var usage = rusage_info_v2()
    let status = withUnsafeMutableBytes(of: &usage) {
        proc_pid_rusage(pid, RUSAGE_INFO_V2, $0.baseAddress?.assumingMemoryBound(to: rusage_info_t?.self))
    }
    return status == 0 ? usage : nil
}

private struct ProcessWallStart: Equatable {
    let seconds: UInt64
    let microseconds: UInt64
}

private func readProcessWallStart(_ pid: pid_t) -> ProcessWallStart? {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
          info.pbi_start_tvsec != 0 || info.pbi_start_tvusec != 0 else { return nil }
    return ProcessWallStart(seconds: info.pbi_start_tvsec, microseconds: info.pbi_start_tvusec)
}

func sampleProcesses() -> (footprints: [ProcessFootprint], cpuTimes: [ProcessCPUTime])? {
    let estimated = proc_listallpids(nil, 0)
    guard estimated > 0 else { return nil }
    var pids = [pid_t](repeating: 0, count: Int(estimated) * 2)
    let capacity = Int32(pids.count * MemoryLayout<pid_t>.stride)
    let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, capacity) }
    guard count > 0 else { return nil }
    var pathBytes = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
    var footprints: [ProcessFootprint] = []
    var cpuTimes: [ProcessCPUTime] = []
    for pid in pids.prefix(Int(count)) where pid > 0 {
        if Task.isCancelled { return nil }
        // Bracket the path lookup so a recycled PID cannot pair an old path with new counters.
        guard let start = readProcessUsage(pid)?.ri_proc_start_abstime else { continue }
        let wallStart = start == 0 ? readProcessWallStart(pid) : nil
        let capacity = UInt32(pathBytes.count)
        let length = pathBytes.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, capacity) }
        guard length > 0, let usage = readProcessUsage(pid), usage.ri_proc_start_abstime == start else { continue }
        // A verified wall-clock start can keep RAM attribution, but cannot date CPU ticks.
        if start == 0 {
            guard let wallStart, wallStart == readProcessWallStart(pid) else { continue }
        }
        let executablePath = String(decoding: pathBytes.prefix(Int(length)), as: UTF8.self)
        let attributionKey = ProcessAttributionKey(pid: pid, executablePath: executablePath)
        footprints.append(ProcessFootprint(attributionKey: attributionKey, bytes: usage.ri_phys_footprint))
        if start != 0 {
            cpuTimes.append(ProcessCPUTime(attributionKey: attributionKey, startAbstime: start,
                                           cpuTicks: usage.ri_user_time + usage.ri_system_time))
        }
    }
    return (footprints, cpuTimes)
}

func sampleCPU() -> CPUTicks? {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }

    var stats = host_cpu_load_info_data_t()
    let expectedCount = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.stride)
    var count = expectedCount
    let result = withUnsafeMutablePointer(to: &stats) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(expectedCount)) {
            host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
        }
    }
    guard result == KERN_SUCCESS, count == expectedCount else { return nil }

    // Mach tuple order: CPU_STATE_USER, CPU_STATE_SYSTEM, CPU_STATE_IDLE, CPU_STATE_NICE.
    let (user, system, idle, nice) = stats.cpu_ticks
    return CPUTicks(user: user, system: system, nice: nice, idle: idle)
}

func sampleLogicalCPUs() -> [CPUTicks]? {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }

    var cpuCount: natural_t = 0
    var info: processor_info_array_t?
    var count: mach_msg_type_number_t = 0
    guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &count) == KERN_SUCCESS,
          let info else { return nil }
    defer { vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), vm_size_t(count) * vm_size_t(MemoryLayout<integer_t>.stride)) }

    let stride = Int(CPU_STATE_MAX)
    guard cpuCount > 0, Int(count) == Int(cpuCount) * stride else { return nil }
    return (0..<Int(cpuCount)).map { cpu in
        let ticks = info.advanced(by: cpu * stride)
        return CPUTicks(
            user: UInt32(bitPattern: ticks[Int(CPU_STATE_USER)]),
            system: UInt32(bitPattern: ticks[Int(CPU_STATE_SYSTEM)]),
            nice: UInt32(bitPattern: ticks[Int(CPU_STATE_NICE)]),
            idle: UInt32(bitPattern: ticks[Int(CPU_STATE_IDLE)])
        )
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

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
    private let logicalRows = NSStackView()
    private let logicalScroll = NSScrollView()
    private let sampling = NSTextField(labelWithString: "Sampling…")
    private let ramDetails = NSStackView()
    private let ramApps = NSStackView()
    private var ramBreakdownValues: [(label: NSTextField, bytes: KeyPath<RAMBreakdown, UInt64>)] = []
    private let cpuApps = NSStackView()
    private lazy var topAppsSampling = TopAppsSampling(collect: {
        let processes = sampleProcesses()
        // Close the interval after reading counters, in the same Mach ticks as rusage.
        return (mach_absolute_time(), processes)
    }) { [weak self] rankings in
        self?.renderTopApps(cpu: rankings.cpu, ram: rankings.ram)
    }
    private var logicalValues: [(bar: NSProgressIndicator, label: NSTextField)] = []
    private lazy var monitor = RAMMonitor(sampleCPU: sampleCPU, sampleRAM: sampleRAM, sampleLogicalCPUs: sampleLogicalCPUs) { [weak self] text in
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
                stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 12).isActive = true
                configureLogicalCPUDetails(in: content, below: stack)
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

    private func configureLogicalCPUDetails(in content: NSView, below summary: NSView) {
        let heading = NSTextField(labelWithString: "Logical CPU Usage")
        heading.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        sampling.textColor = .secondaryLabelColor
        logicalRows.orientation = .vertical
        logicalRows.alignment = .leading
        logicalRows.spacing = 6
        logicalScroll.hasVerticalScroller = true
        logicalScroll.drawsBackground = false
        let document = FlippedView()
        logicalScroll.documentView = document
        document.translatesAutoresizingMaskIntoConstraints = false
        logicalRows.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(logicalRows)
        for view in [heading, logicalScroll, sampling] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        let appsHeading = NSTextField(labelWithString: "Top Apps · CPU Usage")
        appsHeading.font = heading.font
        let explanation = NSTextField(labelWithString: "100% = one fully busy logical CPU")
        explanation.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        explanation.textColor = .secondaryLabelColor
        cpuApps.orientation = .vertical
        cpuApps.alignment = .leading
        cpuApps.spacing = 2
        let appsSection = NSStackView(views: [appsHeading, explanation, cpuApps])
        appsSection.orientation = .vertical
        appsSection.alignment = .leading
        appsSection.spacing = 4
        appsSection.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(appsSection)
        let clip = logicalScroll.contentView
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: 14),
            heading.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            logicalScroll.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 8),
            logicalScroll.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            logicalScroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            logicalScroll.bottomAnchor.constraint(equalTo: appsSection.topAnchor, constant: -12),
            appsSection.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            appsSection.trailingAnchor.constraint(equalTo: logicalScroll.trailingAnchor),
            appsSection.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
            cpuApps.widthAnchor.constraint(equalTo: appsSection.widthAnchor),
            cpuApps.heightAnchor.constraint(equalToConstant: 90),
            document.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            document.widthAnchor.constraint(equalTo: clip.widthAnchor),
            logicalRows.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            logicalRows.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            logicalRows.topAnchor.constraint(equalTo: document.topAnchor),
            logicalRows.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            sampling.topAnchor.constraint(equalTo: logicalScroll.topAnchor),
            sampling.leadingAnchor.constraint(equalTo: heading.leadingAnchor)
        ])
    }

    private func updateLogicalCPUDetails() {
        guard let usage = monitor.logicalCPUUsage else {
            logicalScroll.isHidden = true
            sampling.isHidden = false
            return
        }
        sampling.isHidden = true
        logicalScroll.isHidden = false
        if logicalValues.count != usage.count {
            logicalRows.arrangedSubviews.forEach { $0.removeFromSuperview() }
            logicalValues = usage.indices.map { index in
                let name = "CPU \(index + 1)"
                let title = NSTextField(labelWithString: name)
                let bar = NSProgressIndicator()
                bar.isIndeterminate = false
                bar.maxValue = 100
                bar.setAccessibilityLabel(name)
                let label = NSTextField(labelWithString: "")
                label.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
                label.alignment = .right
                let row = NSStackView(views: [title, bar, label])
                row.alignment = .centerY
                title.widthAnchor.constraint(equalToConstant: 56).isActive = true
                label.widthAnchor.constraint(equalToConstant: 44).isActive = true
                logicalRows.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: logicalRows.widthAnchor).isActive = true
                return (bar, label)
            }
        }
        for (value, percentage) in zip(logicalValues, usage) {
            value.bar.doubleValue = percentage
            value.label.stringValue = "\(Int(percentage.rounded()))%"
        }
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
        renderAppRows(cpu?.map { ($0.name, "\(Int($0.percentage.rounded()))%") },
                      in: cpuApps, emptyMessage: "No active apps", placeholderColor: .secondaryLabelColor)
        renderAppRows(ram?.map { ($0.name, Self.formatBytes($0.bytes)) },
                      in: ramApps, emptyMessage: "No app footprints available")
    }

    private func renderAppRows(_ rows: [(name: String, value: String)]?, in stack: NSStackView,
                               emptyMessage: String, placeholderColor: NSColor? = nil) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let rows, !rows.isEmpty {
            for row in rows {
                addUsageRow(row.name, row.value, to: stack)
            }
        } else {
            let label = NSTextField(labelWithString: rows == nil ? "Sampling…" : emptyMessage)
            if let placeholderColor { label.textColor = placeholderColor }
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
        monitor.refreshLogicalCPUs(reset: true)
        updateLogicalCPUDetails()
        logicalScroll.documentView?.scroll(.zero)
        topAppsSampling.start()
        renderTopApps(cpu: nil, ram: nil)
        refreshTopApps()
        let timer = Timer(timeInterval: 5, target: self, selector: #selector(refreshDetails(_:)), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        detailsTimer = timer
    }

    @objc private func refreshDetails(_ timer: Timer) {
        guard detailsTimer === timer, popover.isShown else { return }
        monitor.refreshLogicalCPUs()
        updateLogicalCPUDetails()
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

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
