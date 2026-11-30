import AppKit
import Darwin

func sampleRAM() -> Double? {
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
    let usedPages = appPages + Int64(stats.wire_count) + Int64(stats.compressor_page_count)
    let percentage = 100 * Double(usedPages) * Double(pageSize) / Double(installedBytes)
    return min(percentage, 100)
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
        let size = NSSize(width: 300, height: 320)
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
                stack.centerYAnchor.constraint(equalTo: content.centerYAnchor).isActive = true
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
        let clip = logicalScroll.contentView
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: 14),
            heading.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            logicalScroll.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 8),
            logicalScroll.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            logicalScroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            logicalScroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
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

    private func restartDetailsTimer() {
        detailsTimer?.invalidate()
        monitor.refreshLogicalCPUs(reset: true)
        updateLogicalCPUDetails()
        logicalScroll.documentView?.scroll(.zero)
        let timer = Timer(timeInterval: 5, target: self, selector: #selector(refreshDetails(_:)), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        detailsTimer = timer
    }

    @objc private func refreshDetails(_ timer: Timer) {
        guard popover.isShown else { return }
        monitor.refreshLogicalCPUs()
        updateLogicalCPUDetails()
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
        detailsTimer?.invalidate()
        detailsTimer = nil
        clickMonitors.forEach(NSEvent.removeMonitor)
        clickMonitors.removeAll()
    }

    private func updatePopoverValues() {
        cpuValue.stringValue = monitor.cpuText
        ramValue.stringValue = monitor.ramText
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
        detailsTimer?.invalidate()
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
