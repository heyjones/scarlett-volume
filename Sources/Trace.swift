// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Optional timing trace for diagnosing input latency.
/// Enabled with `open --env SCARLETT_TRACE=/path/to/trace.log "Scarlett Volume.app"`.
/// Logging is handed off to a background queue, so the event tap only pays for
/// one async dispatch.
enum Trace {
    private static let path = ProcessInfo.processInfo.environment["SCARLETT_TRACE"]
    static let enabled = path != nil
    private static let queue = DispatchQueue(label: "scarlett.trace", qos: .utility)
    private static let handle: FileHandle? = {
        guard let path else { return nil }
        FileManager.default.createFile(atPath: path, contents: nil)
        return FileHandle(forWritingAtPath: path)
    }()

    /// Monotonic time in milliseconds, on the same clock as CGEvent timestamps.
    static func nowMs() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e6 }

    static func log(_ message: @autoclosure () -> String) {
        guard enabled else { return }
        let t = nowMs()
        let m = message()
        queue.async {
            handle?.write(String(format: "%.1f %@\n", t, m).data(using: .utf8)!)
        }
    }
}
