import OSLog

/// Unified-logging helpers so launch and monitor failures are observable from
/// Console or `log stream --predicate 'subsystem == "com.edgepilot.local"'`
/// instead of disappearing silently.
enum Log {
    private static let lifecycleLogger = Logger(subsystem: "com.edgepilot.local", category: "lifecycle")
    private static let inputLogger = Logger(subsystem: "com.edgepilot.local", category: "input")
    private static let actionLogger = Logger(subsystem: "com.edgepilot.local", category: "actions")

    static func lifecycle(_ message: String) {
        lifecycleLogger.info("\(message, privacy: .public)")
    }

    static func input(_ message: String) {
        inputLogger.info("\(message, privacy: .public)")
    }

    static func failure(_ message: String) {
        actionLogger.error("\(message, privacy: .public)")
    }
}
