import Foundation
import os.log

private let logger = Logger(subsystem: "com.cryptoverso.myagentslimit", category: "MemoryGuard")

/// Hard ceiling on the app's own memory. macOS offers no per-process limit an
/// unprivileged app can set on itself, so the app measures its footprint and
/// quits when it stays above the ceiling: a missing menu bar item is better
/// than a frozen Mac.
final class MemoryGuard: @unchecked Sendable {
    static let defaultLimit: UInt64 = 500 * 1024 * 1024

    private let limit: UInt64
    private let footprint: () -> UInt64?
    private let onExceeded: (UInt64) -> Void
    private let queue = DispatchQueue(label: "com.cryptoverso.myagentslimit.memory-guard", qos: .utility)
    private var timer: DispatchSourceTimer?

    init(
        limit: UInt64 = MemoryGuard.defaultLimit,
        footprint: @escaping () -> UInt64? = MemoryGuard.currentFootprint,
        // `_exit` on purpose: `exit` runs atexit handlers, which can block.
        onExceeded: @escaping (UInt64) -> Void = { _ in _exit(EXIT_FAILURE) }
    ) {
        self.limit = limit
        self.footprint = footprint
        self.onExceeded = onExceeded
    }

    func start(interval: TimeInterval = 2) {
        queue.async { [weak self] in
            guard let self, self.timer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(1))
            timer.setEventHandler { [weak self] in self?.check() }
            timer.resume()
            self.timer = timer
        }
    }

    /// Freed-but-retained heap pages count toward the footprint, so they go
    /// back to the system before the ceiling is enforced.
    func check() {
        guard let before = footprint(), before > limit else { return }
        malloc_zone_pressure_relief(nil, 0)
        guard let after = footprint(), after > limit else { return }
        logger.fault("Footprint \(after / 1_048_576) MB above the \(self.limit / 1_048_576) MB ceiling, quitting")
        onExceeded(after)
    }

    /// Same figure Activity Monitor shows in its Memory column.
    static func currentFootprint() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : nil
    }
}
