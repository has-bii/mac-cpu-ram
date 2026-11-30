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

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var timer: Timer?
    private lazy var monitor = RAMMonitor(sample: sampleRAM) { [weak self] text in
        self?.item.button?.title = text
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let quit = menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        item.menu = menu
        monitor.refresh()

        let timer = Timer(timeInterval: 5, target: self, selector: #selector(refresh(_:)), userInfo: nil, repeats: true)
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
    }

    @objc private func refresh(_ timer: Timer) {
        monitor.refresh()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
